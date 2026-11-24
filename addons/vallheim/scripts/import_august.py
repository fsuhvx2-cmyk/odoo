#!/usr/bin/env python3
"""Импорт Август.xlsx → Vallheim (запускать через odoo shell).

Пример:
  odoo shell -c odoo.conf --addons-path=... -d odoo < addons/vallheim/scripts/import_august.py
"""
import json
from pathlib import Path

from odoo import fields
from odoo.fields import Command

DATA = Path("/home/aleksia/projects/odoo/addons/vallheim/scripts/august_import.json")
events_data = json.loads(DATA.read_text(encoding="utf-8"))

env = env  # noqa: F821 — odoo shell
cr = env.cr

Product = env["product.product"]
Employee = env["hr.employee"]
City = env["vallheim.city"]
Venue = env["vallheim.venue"]
Event = env["vallheim.event"]
Issue = env["vallheim.issue"]
Expense = env["vallheim.event.expense"]
Warehouse = env["stock.warehouse"].search([("company_id", "=", env.company.id)], limit=1)
if not Warehouse:
    raise SystemExit("Нет склада в компании")

# --- сотрудники ---
emp_by_name = {}
for name in sorted({p for e in events_data for p in e["people"]}):
    emp = Employee.search([("name", "=", name)], limit=1)
    if not emp:
        emp = Employee.create({"name": name})
    emp_by_name[name] = emp
print("employees", {k: v.id for k, v in emp_by_name.items()})

# --- города / площадки ---
city_by_name = {}
venue_by_key = {}
for e in events_data:
    city = city_by_name.get(e["city"])
    if not city:
        city = City.search([("name", "=", e["city"])], limit=1)
        if not city:
            city = City.create({"name": e["city"]})
        city_by_name[e["city"]] = city
    key = (e["city"], e["venue"])
    if key not in venue_by_key:
        venue = Venue.search([("city_id", "=", city.id), ("name", "=", e["venue"])], limit=1)
        if not venue:
            venue = Venue.create(
                {
                    "name": e["venue"],
                    "city_id": city.id,
                    "venue_type": "market",
                }
            )
        venue_by_key[key] = venue

# --- товары (алиас + цена) ---
# qty в Excel — граммы (или штуки для крафт/майки/леденец); храним как Unit
product_by_key = {}
for e in events_data:
    for line in e["issued"] + e["returned"]:
        key = line["key"]
        if key in product_by_key:
            continue
        code = f"AUG-{abs(hash(key)) % 10_000_000:07d}"
        existing = Product.search([("default_code", "=", code)], limit=1)
        if existing:
            product_by_key[key] = existing
            continue
        # имя с ценой, чтобы различать мармелад 2.7 / 1.5
        display = f"{line['name']} ({line['unit_price']:g})"
        prod = Product.create(
            {
                "name": display,
                "default_code": code,
                "lst_price": line["unit_price"],
                "standard_price": line["unit_price"],
                "type": "consu",
                "is_storable": True,
            }
        )
        product_by_key[key] = prod
print("products", len(product_by_key))


def make_admin_lines(lines):
    cmds = []
    for line in lines:
        prod = product_by_key[line["key"]]
        cmds.append(
            Command.create(
                {
                    "product_id": prod.id,
                    "qty": line["qty"],
                    "unit_price": line["unit_price"],
                    "cost_price": line["unit_price"],
                }
            )
        )
    return cmds


created = []
for e in events_data:
    # не дублируем повторный импорт по имени
    exists = Event.search([("name", "=", e["name"])], limit=1)
    if exists:
        print("skip existing", e["name"], exists.id)
        continue

    recipient = emp_by_name[e["people"][0]]
    venue = venue_by_key[(e["city"], e["venue"])]
    event = Event.create(
        {
            "name": e["name"],
            "venue_id": venue.id,
            "warehouse_id": Warehouse.id,
            "recipient_id": recipient.id,
            "date_from": e["date_from"],
            "date_to": e["date_to"],
            "status": "draft",
            "trade_kind": "offsite",
            "amount_cash": e["amount_cash"],
            "amount_card": e["amount_card"],
            "amount_transfer": 0.0,
            "rent_amount": e["rent_amount"],
            "notes": e["notes"],
        }
    )
    event._ensure_event_location()

    if e.get("expenses_extra"):
        Expense.create(
            {
                "event_id": event.id,
                "amount": e["expenses_extra"],
                "category": "other",
                "description": "Расходы из Август.xlsx (сумма полей «расходы»)",
                "document_date": e["date_to"],
            }
        )

    # выдача / возврат без складской проводки (история), state=done для P&L
    if e["issued"]:
        issue = Issue.create(
            {
                "event_id": event.id,
                "doc_kind": "issue",
                "warehouse_id": Warehouse.id,
                "location_src_id": Warehouse.lot_stock_id.id,
                "location_dest_id": event.location_id.id,
                "employee_id": recipient.id,
                "issue_admin_line_ids": make_admin_lines(e["issued"]),
                "notes": "Импорт: выдача (без сверки фото / без складского move)",
            }
        )
        issue.write({"state": "done"})

    if e["returned"]:
        ret = Issue.create(
            {
                "event_id": event.id,
                "doc_kind": "return",
                "warehouse_id": Warehouse.id,
                "location_src_id": event.location_id.id,
                "location_dest_id": Warehouse.lot_stock_id.id,
                "employee_id": recipient.id,
                "issue_admin_line_ids": make_admin_lines(e["returned"]),
                "notes": "Импорт: возврат (без сверки фото / без складского move)",
            }
        )
        ret.write({"state": "done"})

    event.write({"status": "closed"})
    event.invalidate_recordset()
    created.append(
        {
            "id": event.id,
            "name": event.name,
            "turnover": event.turnover,
            "issued": event.goods_issued_amount,
            "returned": event.goods_returned_amount,
            "tasting": event.tasting_value,
            "profit": event.profit,
        }
    )
    print(
        "OK",
        event.code,
        event.name,
        "ТО",
        event.turnover,
        "выд",
        round(event.goods_issued_amount, 2),
        "возв",
        round(event.goods_returned_amount, 2),
    )

env.cr.commit()
print("CREATED", len(created))
for row in created:
    print(row)
