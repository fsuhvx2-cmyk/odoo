from collections import defaultdict

from odoo import api, fields, models
from odoo.exceptions import AccessError, UserError
from odoo.fields import Command


class VallheimMobileApi(models.AbstractModel):
    """RPC для телефона. Не копия Odoo: только выезд — отпуск, приёмка, касса, расчёт.

    Клиент: JSON-RPC /jsonrpc, service=object, execute_kw на эту модель.
    """

    _name = "vallheim.mobile.api"
    _description = "Vallheim mobile RPC"

    API_VERSION = 6

    def _event(self, event_id, operation="read"):
        event = self.env["vallheim.event"].browse(event_id)
        if not event.exists():
            raise UserError("Мероприятие не найдено.")
        event.check_access(operation)
        return event

    def _issue(self, issue_id, operation="read"):
        issue = self.env["vallheim.issue"].browse(issue_id)
        if not issue.exists():
            raise UserError("Документ выдачи не найден.")
        issue.check_access(operation)
        return issue

    def _my_employee(self):
        return self.env["hr.employee"].search([("user_id", "=", self.env.user.id)], limit=1)

    def _is_admin_or_wh(self):
        user = self.env.user
        return bool(
            user.has_group("vallheim.group_admin")
            or user.has_group("vallheim.group_warehouse")
            or user.has_group("base.group_system")
        )

    def _assert_director(self):
        user = self.env.user
        if not (
            user.has_group("vallheim.group_admin")
            or user.has_group("base.group_system")
        ):
            raise AccessError("Только директор.")

    def _is_issue_recipient(self, issue):
        if self._is_admin_or_wh():
            return True
        emp = self._my_employee()
        if not emp:
            return False
        if emp == issue.employee_id:
            return True
        event = issue.event_id
        if event.recipient_id == emp:
            return True
        return emp in event.employee_ids

    def _assert_can_edit_emp(self, issue):
        if self._is_admin_or_wh():
            return
        if not self._is_issue_recipient(issue):
            raise AccessError("Строки сотрудника может править получатель или админ.")

    def _assert_can_edit_admin(self, _issue):
        if not self._is_admin_or_wh():
            raise AccessError("Строки админа — склад или директор.")

    def _line_dump(self, line, with_photo=False):
        data = {
            "id": line.id,
            "product_id": line.product_id.id,
            "product_name": line.product_id.display_name,
            "qty": line.qty,
            "notes": getattr(line, "notes", None) or "",
            "has_photo": bool(getattr(line, "photo", False)),
            # Для live-таблицы: клиент перезапрашивает фото при смене write_date.
            "write_date": fields.Datetime.to_string(line.write_date) if line.write_date else "",
        }
        if hasattr(line, "unit_price"):
            data["unit_price"] = line.unit_price or 0.0
            data["amount"] = line.amount or 0.0
        if with_photo and getattr(line, "photo", False):
            data["photo"] = line.photo.decode("utf-8") if isinstance(line.photo, bytes) else line.photo
        return data

    def _sync_o2m_lines(self, issue, field_name, lines, *, phase_value, employee=False):
        """Сохранить список строк без clear(): update/create/delete по id.

        Так живая таблица второй стороны не теряет id и кэш фото.
        """
        records = getattr(issue, field_name)
        existing = {rec.id: rec for rec in records}
        commands = []
        seen = set()
        for raw in lines or []:
            product = self.env["product.product"].browse(int(raw["product_id"]))
            if not product.exists():
                raise UserError("Товар не найден.")
            vals = {
                "phase": phase_value,
                "product_id": product.id,
                "qty": float(raw.get("qty") or 0),
            }
            if employee:
                vals["notes"] = raw.get("notes") or ""
                photo = raw.get("photo")
                if photo:
                    vals["photo"] = photo
                    vals["photo_filename"] = raw.get("photo_filename") or "photo.jpg"
            else:
                vals["unit_price"] = float(raw.get("unit_price") or product.lst_price or 0)
                vals["cost_price"] = float(raw.get("cost_price") or product.standard_price or 0)

            line_id = int(raw["id"]) if raw.get("id") else None
            if line_id and line_id in existing:
                # Без нового photo поле не трогаем — иначе Binary обнулится.
                commands.append(Command.update(line_id, vals))
                seen.add(line_id)
            else:
                if employee and not vals.get("photo") and raw.get("id"):
                    # Клиент мог прислать устаревший id — создаём без фото, если нет.
                    pass
                commands.append(Command.create(vals))
        for line_id in existing:
            if line_id not in seen:
                commands.append(Command.delete(line_id))
        # sudo: у продавца нет стабильного unlink в ACL на массовую замену; права уже проверены.
        issue.sudo().write({field_name: commands})

    def _match_dump(self, rows):
        return [
            {
                "product_id": r.product_id.id,
                "product_name": r.product_id.display_name,
                "qty_admin": r.qty_admin,
                "qty_employee": r.qty_employee,
                "qty_diff": r.qty_diff,
                "status": r.status,
            }
            for r in rows
        ]

    def _issue_dump(self, issue):
        issue.ensure_one()
        event = issue.event_id
        active_phase = (
            "receive"
            if issue.state
            in ("return_draft", "return_issued", "return_matched", "returned")
            else "issue"
        )
        is_wh = self._is_admin_or_wh()
        is_recipient = self._is_issue_recipient(issue)

        def phase_block(phase):
            if phase == "issue":
                emp_lines = issue.issue_emp_line_ids
                admin_lines = issue.issue_admin_line_ids
                match_rows = issue.issue_match_ids
                match_ok = issue.issue_match_ok
                can_edit_emp = issue.state == "draft" and (is_wh or is_recipient)
                can_edit_admin = issue.state == "draft" and is_wh
            else:
                emp_lines = issue.return_emp_line_ids
                admin_lines = issue.return_admin_line_ids
                match_rows = issue.return_issue_match_ids
                match_ok = issue.return_issue_match_ok
                can_edit_emp = issue.state == "return_draft" and (is_wh or is_recipient)
                can_edit_admin = issue.state == "return_draft" and is_wh
            return {
                "emp_lines": [self._line_dump(l) for l in emp_lines],
                "admin_lines": [self._line_dump(l) for l in admin_lines],
                "match": self._match_dump(match_rows),
                "match_ok": match_ok,
                "can_edit_emp": can_edit_emp,
                "can_edit_admin": can_edit_admin,
                "started": phase == "issue" or issue.state in (
                    "return_draft",
                    "return_issued",
                    "return_matched",
                    "returned",
                ),
            }

        return {
            "id": issue.id,
            "name": issue.name,
            "state": issue.state,
            "active_phase": active_phase,
            "event_id": event.id,
            "event_name": event.event_label(),
            "event_status": event.status,
            "employee_id": issue.employee_id.id,
            "employee_name": issue.employee_id.name,
            "issue_match_ok": issue.issue_match_ok,
            "return_match_ok": issue.return_issue_match_ok,
            "qty_issue_admin": issue.qty_issue_admin,
            "qty_issue_emp": issue.qty_issue_emp,
            "qty_receive_admin": issue.qty_receive_admin,
            "qty_receive_emp": issue.qty_receive_emp,
            "amount_total": issue.amount_total or 0.0,
            "can_edit_emp": is_wh or is_recipient,
            "can_edit_admin": is_wh,
            "issue": phase_block("issue"),
            "receive": phase_block("receive"),
            "actions": {
                "match_issue": bool(issue.show_match_issue) and is_wh,
                "start_receive": bool(issue.show_start_receive) and is_wh,
                "match_receive": bool(issue.show_match_return_issue) and is_wh,
                "fill_receive_stock": issue.state == "return_draft" and is_wh,
            },
            # legacy flat keys for older clients
            "issue_emp_lines": [self._line_dump(l) for l in issue.issue_emp_line_ids],
            "issue_admin_lines": [self._line_dump(l) for l in issue.issue_admin_line_ids],
            "issue_match": self._match_dump(issue.issue_match_ids),
            "receive_emp_lines": [self._line_dump(l) for l in issue.return_emp_line_ids],
            "receive_admin_lines": [self._line_dump(l) for l in issue.return_admin_line_ids],
            "receive_match": self._match_dump(issue.return_issue_match_ids),
        }

    def _issue_list_dump(self, issue):
        issue.ensure_one()
        event = issue.event_id
        active_phase = (
            "receive"
            if issue.state
            in ("return_draft", "return_issued", "return_matched", "returned")
            else "issue"
        )
        phase_label = {
            "draft": "Отпуск",
            "issued": "Отпуск сверен",
            "matched": "Отпуск сверен",
            "done": "На площадке",
            "return_draft": "Приёмка",
            "return_issued": "Приёмка",
            "return_matched": "Приёмка сверена",
            "returned": "На складе",
            "cancel": "Отменено",
        }.get(issue.state, issue.state)
        return {
            "id": issue.id,
            "name": issue.name,
            "doc_kind": issue.doc_kind,
            "state": issue.state,
            "active_phase": active_phase,
            "phase_label": phase_label,
            "event_id": event.id,
            "event_name": event.event_label(),
            "event_status": event.status,
            "employee_id": issue.employee_id.id,
            "employee_name": issue.employee_id.name,
            "amount_total": issue.amount_total or 0.0,
            "issue_match_ok": issue.issue_match_ok,
            "return_match_ok": issue.return_issue_match_ok,
        }

    def _settlement_list_dump(self, settlement):
        settlement.ensure_one()
        return {
            "id": settlement.id,
            "event_id": settlement.event_id.id,
            "event_name": settlement.event_id.event_label(),
            "status": settlement.status,
            "total_payout": settlement.total_payout or 0.0,
            "director_due": settlement.director_due or 0.0,
            "share_percent": settlement.share_percent,
        }

    @api.model
    def bootstrap(self):
        user = self.env.user
        company = self.env.company
        groups = set(user.groups_id.mapped("id"))
        xmlids = {
            "admin": "vallheim.group_admin",
            "warehouse": "vallheim.group_warehouse",
            "seller": "vallheim.group_seller",
        }
        roles = {}
        for role, xid in xmlids.items():
            group = self.env.ref(xid, raise_if_not_found=False)
            roles[role] = bool(group) and group.id in groups
        if user.has_group("base.group_system"):
            roles["admin"] = True
        emp = self._my_employee()
        return {
            "api_version": self.API_VERSION,
            "user": {
                "id": user.id,
                "name": user.name,
                "login": user.login,
                "employee_id": emp.id or None,
                "employee_name": emp.name or None,
            },
            "company": {
                "id": company.id,
                "name": company.name,
                "region": company.vallheim_region or "",
            },
            "roles": roles,
            "persona": (
                "admin"
                if roles.get("admin")
                else "warehouse"
                if roles.get("warehouse")
                else "seller"
            ),
            "menus": {
                "employees": self._can_employees_menu(),
                "inventory": self._can_inventory_menu(),
                "organizers": self._can_organizers_menu(),
            },
        }

    def _can_organizers_menu(self):
        return self._is_admin_or_wh()

    @api.model
    def dashboard(self):
        Event = self.env["vallheim.event"]
        Issue = self.env["vallheim.issue"]
        Settlement = self.env["vallheim.settlement"]
        company = self.env.company.id
        emp = self._my_employee()
        open_event_states = ("draft", "confirmed", "active")
        open_issue_states = (
            "draft",
            "issued",
            "matched",
            "done",
            "return_draft",
            "return_issued",
            "return_matched",
        )
        event_domain = [("company_id", "=", company), ("status", "in", open_event_states)]
        issue_domain = [
            ("company_id", "=", company),
            ("doc_kind", "!=", "return"),
            ("state", "in", open_issue_states),
        ]
        my_events = my_issues = 0
        if emp:
            my_events = Event.search_count(event_domain + [("recipient_id", "=", emp.id)])
            my_issues = Issue.search_count(issue_domain + [("employee_id", "=", emp.id)])
        data = {
            "active_events": Event.search_count(event_domain),
            "my_events": my_events,
            "open_issues": Issue.search_count(issue_domain),
            "my_open_issues": my_issues,
            "issue_draft": Issue.search_count(
                issue_domain + [("state", "=", "draft")]
            ),
            "issue_receive": Issue.search_count(
                issue_domain
                + [("state", "in", ("return_draft", "return_issued", "return_matched"))]
            ),
            "settlements_draft": Settlement.search_count(
                [("company_id", "=", company), ("status", "=", "draft")]
            ),
        }
        if self._can_employees_menu():
            data["employees"] = self.env["hr.employee"].search_count(
                [("company_id", "in", self.env.companies.ids)]
            )
        if self._can_inventory_menu():
            data["open_pickings"] = self.env["stock.picking"].search_count(
                [
                    ("company_id", "in", self.env.companies.ids),
                    ("state", "not in", ("done", "cancel")),
                ]
            )
        if self._can_organizers_menu():
            data["organizers"] = self.env["vallheim.organizer"].search_count(
                [("company_id", "=", company)]
            )
        return data

    @api.model
    def event_list(self, statuses=None, mine=False):
        domain = [("company_id", "=", self.env.company.id)]
        if statuses:
            domain.append(("status", "in", list(statuses)))
        if mine:
            emp = self._my_employee()
            if not emp:
                return []
            domain.append(("recipient_id", "=", emp.id))
        events = self.env["vallheim.event"].search(domain, limit=80, order="date_from desc, id desc")
        return [e.api_dump() for e in events]

    @api.model
    def issue_list(self, mine=False, phase=None, limit=80):
        """Список единых документов «выдача + приёмка». phase: issue | receive | None."""
        domain = [
            ("company_id", "=", self.env.company.id),
            ("doc_kind", "=", "issue"),
            ("state", "!=", "cancel"),
        ]
        if mine:
            emp = self._my_employee()
            if not emp:
                return []
            domain.append(("employee_id", "=", emp.id))
        if phase == "issue":
            domain.append(("state", "in", ("draft", "issued", "matched", "done")))
        elif phase == "receive":
            domain.append(
                ("state", "in", ("return_draft", "return_issued", "return_matched", "returned"))
            )
        issues = self.env["vallheim.issue"].search(domain, limit=limit, order="id desc")
        return [self._issue_list_dump(i) for i in issues]

    @api.model
    def settlement_list(self, limit=80):
        if not self._is_admin_or_wh():
            raise AccessError("Расчёты доступны директору или складу.")
        settlements = self.env["vallheim.settlement"].search(
            [("company_id", "=", self.env.company.id)],
            limit=limit,
            order="id desc",
        )
        return [self._settlement_list_dump(s) for s in settlements]

    @api.model
    def event_get(self, event_id):
        event = self._event(event_id)
        data = event.api_dump(with_lines=True)
        data["pl"] = event.api_get_pl()
        issue = event._goods_issue()
        data["issue"] = self._issue_dump(issue) if issue else None
        return data

    @api.model
    def event_confirm(self, event_id):
        event = self._event(event_id, "write")
        event.action_confirm()
        return self.event_get(event.id)

    @api.model
    def event_start(self, event_id):
        event = self._event(event_id, "write")
        event.action_start()
        return self.event_get(event.id)

    @api.model
    def event_close(self, event_id):
        event = self._event(event_id, "write")
        event.action_close()
        return self.event_get(event.id)

    @api.model
    def event_start_return(self, event_id):
        """Приёмка товара — как action_create_return на мероприятии."""
        event = self._event(event_id, "write")
        if not self._is_admin_or_wh():
            raise AccessError("Приёмку начинают склад или директор.")
        issue = event._goods_issue()
        if not issue:
            raise UserError("Нет документа выдачи. Сначала оформите отпуск.")
        if issue.state == "done":
            issue.action_start_return()
        elif issue.state not in ("return_draft", "return_issued", "return_matched", "returned"):
            raise UserError("Сначала проведите отпуск на площадку.")
        return self.event_get(event.id)

    @api.model
    def event_set_turnover(self, event_id, amount_cash=0, amount_card=0, amount_transfer=0, notes=""):
        event = self._event(event_id, "write")
        event.assert_can_edit_cash()
        event.write(
            {
                "amount_cash": amount_cash,
                "amount_card": amount_card,
                "amount_transfer": amount_transfer,
            }
        )
        if notes:
            event.notes = "\n".join(part for part in (event.notes or "", notes) if part)
        return event.api_get_pl()

    @api.model
    def close_day(self, event_id, report_date, amount_cash=0, amount_card=0, amount_transfer=0, notes=""):
        return self.event_set_turnover(event_id, amount_cash, amount_card, amount_transfer, notes)

    @api.model
    def event_pl(self, event_id):
        return self._event(event_id).api_get_pl()

    @api.model
    def settlement_preview(self, event_id, share_percent=None):
        event = self._event(event_id)
        percent = share_percent if share_percent is not None else (event.goods_share_percent or 60.0)
        return self.env["vallheim.settlement"].api_preview(event.id, percent)

    @api.model
    def settlement_finalize(self, event_id, share_percent=None):
        """Создать/обновить draft расчёта и зафиксировать."""
        self._assert_director()
        event = self._event(event_id, "write")
        if event.status != "closed":
            raise UserError("Расчёт доступен после закрытия мероприятия.")
        if not event._has_return_done():
            raise UserError("Сначала завершите приёмку товара.")
        Settlement = self.env["vallheim.settlement"]
        settlement = Settlement.search([("event_id", "=", event.id)], limit=1)
        percent = share_percent if share_percent is not None else (event.goods_share_percent or 60.0)
        if not settlement:
            settlement = Settlement.create(
                {
                    "event_id": event.id,
                    "share_percent": percent,
                }
            )
        elif settlement.status != "finalized":
            settlement.share_percent = percent
        if settlement.status != "finalized":
            settlement._rebuild_lines()
            settlement.action_finalize()
        return settlement.api_dump()

    @api.model
    def product_search(self, query="", limit=30):
        domain = [("sale_ok", "=", True)]
        if query:
            domain = ["|", ("name", "ilike", query), ("default_code", "ilike", query)] + domain
        products = self.env["product.product"].search(domain, limit=limit)
        return [self._product_dump(p) for p in products]

    def _product_dump(self, product):
        return {
            "id": product.id,
            "name": product.display_name,
            "code": product.default_code or "",
            "lst_price": product.lst_price or 0.0,
            "standard_price": product.standard_price or 0.0,
        }

    @api.model
    def product_catalog(self, limit=5000):
        """Полный каталог для offline-поиска в мобилке (как номенклатура platform)."""
        products = self.env["product.product"].search(
            [("sale_ok", "=", True)],
            limit=int(limit or 5000),
            order="name, id",
        )
        return {
            "count": len(products),
            "items": [self._product_dump(p) for p in products],
        }

    @api.model
    def issue_get(self, issue_id):
        return self._issue_dump(self._issue(issue_id))

    @api.model
    def issue_line_photo(self, line_id):
        line = self.env["vallheim.issue.emp.line"].browse(int(line_id))
        if not line.exists():
            raise UserError("Строка не найдена.")
        line.issue_id.check_access("read")
        if not line.photo:
            return {"line_id": line.id, "photo": None, "photo_filename": None}
        blob = line.photo
        if isinstance(blob, bytes):
            photo = blob.decode("utf-8")
        else:
            photo = blob
        return {
            "line_id": line.id,
            "photo": photo,
            "photo_filename": line.photo_filename or "photo.jpg",
        }

    @api.model
    def issue_start(self, event_id):
        event = self._event(event_id, "read")
        if not self._is_admin_or_wh():
            raise AccessError("Начать отпуск может склад или директор.")
        action = event.action_start_issue()
        issue = self.env["vallheim.issue"].browse(action["res_id"])
        return self._issue_dump(issue)

    @api.model
    def issue_save_emp_lines(self, issue_id, phase, lines):
        """phase: issue | receive. lines: [{id?, product_id, qty, photo?, notes?}]

        Построчный live: клиент шлёт полный актуальный список; id сохраняются.
        """
        issue = self._issue(issue_id, "write")
        self._assert_can_edit_emp(issue)
        if phase == "issue":
            if issue.state != "draft":
                raise UserError("Отпуск сотрудника правится в черновике.")
            field = "issue_emp_line_ids"
            phase_value = "issue"
        elif phase == "receive":
            if issue.state != "return_draft":
                raise UserError("Приёмка сотрудника — после «Начать приёмку».")
            field = "return_emp_line_ids"
            phase_value = "return"
        else:
            raise UserError("Неизвестный этап.")
        self._sync_o2m_lines(
            issue, field, lines, phase_value=phase_value, employee=True
        )
        return self._issue_dump(issue)

    @api.model
    def issue_save_admin_lines(self, issue_id, phase, lines):
        """phase: issue | receive. lines: [{id?, product_id, qty, unit_price?, cost_price?}]"""
        issue = self._issue(issue_id, "write")
        self._assert_can_edit_admin(issue)
        if phase == "issue":
            if issue.state != "draft":
                raise UserError("Отпуск админа правится в черновике.")
            field = "issue_admin_line_ids"
            phase_value = "issue"
        elif phase == "receive":
            if issue.state != "return_draft":
                raise UserError("Приёмка админа — после «Начать приёмку».")
            field = "return_admin_line_ids"
            phase_value = "return"
        else:
            raise UserError("Неизвестный этап.")
        self._sync_o2m_lines(
            issue, field, lines, phase_value=phase_value, employee=False
        )
        return self._issue_dump(issue)

    @api.model
    def issue_match(self, issue_id):
        issue = self._issue(issue_id, "write")
        if not self._is_admin_or_wh():
            raise AccessError("Сверку отпуска делает склад или директор.")
        issue.action_match_issue()
        return self._issue_dump(issue)

    @api.model
    def receive_start(self, issue_id):
        issue = self._issue(issue_id, "write")
        if not self._is_admin_or_wh():
            raise AccessError("Начать приёмку может склад или директор.")
        issue.action_start_return()
        return self._issue_dump(issue)

    @api.model
    def receive_match(self, issue_id):
        issue = self._issue(issue_id, "write")
        if not self._is_admin_or_wh():
            raise AccessError("Сверку приёмки делает склад или директор.")
        issue.action_match_return_issue()
        return self._issue_dump(issue)

    @api.model
    def issue_fill_from_stock(self, issue_id):
        issue = self._issue(issue_id, "write")
        if not self._is_admin_or_wh():
            raise AccessError("Остатки площадки подтягивает склад или директор.")
        issue.action_fill_from_event_stock()
        return self._issue_dump(issue)

    @api.model
    def stock_reconciliation(self, event_id):
        event = self._event(event_id)
        shipped = defaultdict(float)
        returned = defaultdict(float)
        pickings = event.picking_ids.filtered(lambda p: p.state == "done")
        for picking in pickings:
            for move in picking.move_ids:
                qty = move.quantity
                pid = move.product_id.id
                if picking.vallheim_kind == "shipment_to_event":
                    shipped[pid] += qty
                elif picking.vallheim_kind == "return_from_event":
                    returned[pid] += qty
        on_site = {}
        if event.location_id:
            quants = self.env["stock.quant"].search(
                [
                    ("location_id", "=", event.location_id.id),
                    ("quantity", "!=", 0),
                ]
            )
            for q in quants:
                on_site[q.product_id.id] = on_site.get(q.product_id.id, 0.0) + q.quantity
        product_ids = set(shipped) | set(returned) | set(on_site)
        products = self.env["product.product"].browse(list(product_ids))
        lines = []
        balanced = True
        for product in products:
            pid = product.id
            fact = on_site.get(pid, 0.0)
            expected = shipped[pid] - returned[pid]
            gone = expected - fact
            ok = abs(fact - expected) <= 0.001
            if not ok:
                balanced = False
            lines.append(
                {
                    "product_id": pid,
                    "product_name": product.display_name,
                    "shipped": shipped[pid],
                    "returned": returned[pid],
                    "on_site": fact,
                    "expected_on_site": expected,
                    "gone": gone,
                    "diff": fact - expected,
                    "is_balanced": ok,
                }
            )
        return {
            "event_id": event.id,
            "balanced": balanced,
            "turnover": event.turnover,
            "tasting_value": event.tasting_value,
            "lines": lines,
        }

    def _employee_dump(self, emp):
        emp.ensure_one()
        return {
            "id": emp.id,
            "name": emp.name or "",
            "job_title": emp.job_title or "",
            "work_phone": emp.work_phone or "",
            "work_email": emp.work_email or "",
            "mobile_phone": emp.mobile_phone or "",
            "department": emp.department_id.name if emp.department_id else "",
            "user_id": emp.user_id.id or 0,
            "user_name": emp.user_id.name if emp.user_id else "",
        }

    def _picking_dump(self, picking, with_moves=False):
        picking.ensure_one()
        data = {
            "id": picking.id,
            "name": picking.name or "",
            "state": picking.state or "",
            "origin": picking.origin or "",
            "picking_type": picking.picking_type_id.display_name or "",
            "picking_code": picking.picking_type_id.code or "",
            "scheduled_date": str(picking.scheduled_date.date())
            if picking.scheduled_date
            else "",
            "partner_name": picking.partner_id.display_name if picking.partner_id else "",
            "vallheim_kind": picking.vallheim_kind or "",
            "event_id": picking.vallheim_event_id.id or 0,
            "event_name": picking.vallheim_event_id.display_name if picking.vallheim_event_id else "",
        }
        if with_moves:
            data["moves"] = [
                {
                    "id": move.id,
                    "product_id": move.product_id.id,
                    "product_name": move.product_id.display_name,
                    "qty_demand": move.product_uom_qty,
                    "qty_done": move.quantity,
                    "uom": move.product_uom.name,
                }
                for move in picking.move_ids
            ]
        return data

    def _can_employees_menu(self):
        user = self.env.user
        return bool(
            self._is_admin_or_wh()
            or user.has_group("hr.group_hr_user")
            or user.has_group("hr.group_hr_manager")
        )

    def _can_inventory_menu(self):
        return self._is_admin_or_wh()

    @api.model
    def employee_list(self, search=None, limit=80):
        """Сотрудники — как приложение Odoo /odoo/employees."""
        if not self._can_employees_menu():
            raise AccessError("Нет доступа к справочнику сотрудников.")
        domain = [("company_id", "in", self.env.companies.ids)]
        if search:
            domain.append(("name", "ilike", search))
        employees = self.env["hr.employee"].search(domain, limit=limit, order="name")
        return [self._employee_dump(e) for e in employees]

    @api.model
    def employee_get(self, employee_id):
        if not self._can_employees_menu():
            raise AccessError("Нет доступа к справочнику сотрудников.")
        emp = self.env["hr.employee"].browse(employee_id)
        if not emp.exists():
            raise UserError("Сотрудник не найден.")
        emp.check_access("read")
        return self._employee_dump(emp)

    @api.model
    def picking_list(self, picking_code=None, state=None, limit=80):
        """Складские операции — как приложение Odoo /odoo/inventory."""
        if not self._can_inventory_menu():
            raise AccessError("Нет доступа к складу.")
        domain = [("company_id", "in", self.env.companies.ids)]
        if picking_code:
            domain.append(("picking_type_id.code", "=", picking_code))
        if state:
            domain.append(("state", "=", state))
        else:
            domain.append(("state", "not in", ("cancel",)))
        pickings = self.env["stock.picking"].search(
            domain, limit=limit, order="scheduled_date desc, id desc"
        )
        return [self._picking_dump(p) for p in pickings]

    @api.model
    def picking_get(self, picking_id):
        if not self._can_inventory_menu():
            raise AccessError("Нет доступа к складу.")
        picking = self.env["stock.picking"].browse(picking_id)
        if not picking.exists():
            raise UserError("Складской документ не найден.")
        picking.check_access("read")
        return self._picking_dump(picking, with_moves=True)

    @api.model
    def stock_on_hand(self, search=None, limit=120):
        """Остатки на внутренних локациях склада."""
        if not self._can_inventory_menu():
            raise AccessError("Нет доступа к складу.")
        domain = [
            ("location_id.usage", "=", "internal"),
            ("quantity", ">", 0),
            ("company_id", "in", self.env.companies.ids),
        ]
        if search:
            domain.append(("product_id.display_name", "ilike", search))
        quants = self.env["stock.quant"].search(domain, limit=500)
        by_product = {}
        for q in quants:
            pid = q.product_id.id
            row = by_product.setdefault(
                pid,
                {
                    "product_id": pid,
                    "product_name": q.product_id.display_name,
                    "qty": 0.0,
                    "uom": q.product_uom_id.name,
                },
            )
            row["qty"] += q.quantity
        rows = sorted(by_product.values(), key=lambda r: r["product_name"].lower())
        if search:
            rows = [r for r in rows if search.lower() in r["product_name"].lower()]
        return rows[:limit]

    @api.model
    def city_list(self, limit=80, search=None):
        domain = [("company_id", "=", self.env.company.id), ("is_active", "=", True)]
        if search:
            domain.append(("name", "ilike", search.strip()))
        cities = self.env["vallheim.city"].search(domain, limit=limit, order="name")
        return [c.api_dump() for c in cities]

    @api.model
    def city_create(self, values):
        if not self._is_admin_or_wh():
            raise AccessError("Создавать города может директор или склад.")
        if not isinstance(values, dict):
            raise UserError("Неверный формат данных.")
        name = (values.get("name") or "").strip()
        if not name:
            raise UserError("Укажите название города.")
        existing = self.env["vallheim.city"].search(
            [
                ("company_id", "=", self.env.company.id),
                ("name", "=ilike", name),
            ],
            limit=1,
        )
        if existing:
            return existing.api_dump()
        city = self.env["vallheim.city"].create({"name": name})
        return city.api_dump()

    @api.model
    def event_title_search(self, search=None, limit=40):
        domain = [("company_id", "=", self.env.company.id)]
        if search:
            domain.append(("name", "ilike", search.strip()))
        titles = self.env["vallheim.event.title"].search(domain, limit=limit, order="name")
        return [t.api_dump() for t in titles]

    @api.model
    def organizer_list(self, search=None, limit=80):
        domain = [("company_id", "=", self.env.company.id)]
        if search:
            q = search.strip()
            domain += [
                "|",
                "|",
                ("name", "ilike", q),
                ("phone", "ilike", q),
                ("telegram", "ilike", q),
            ]
        rows = self.env["vallheim.organizer"].search(domain, limit=limit, order="name")
        return [o.api_dump() for o in rows]

    @api.model
    def organizer_get(self, organizer_id):
        org = self.env["vallheim.organizer"].browse(organizer_id)
        if not org.exists():
            raise UserError("Организатор не найден.")
        org.check_access("read")
        return org.api_dump(with_events=True)

    @api.model
    def organizer_create(self, values):
        if not self._is_admin_or_wh():
            raise AccessError("Создавать организаторов может директор или склад.")
        if not isinstance(values, dict):
            raise UserError("Неверный формат данных.")
        org = self.env["vallheim.organizer"].create(
            {
                "name": (values.get("name") or "").strip(),
                "phone": values.get("phone") or "",
                "telegram": values.get("telegram") or "",
                "vk": values.get("vk") or "",
                "instagram": values.get("instagram") or "",
                "website": values.get("website") or "",
                "notes": values.get("notes") or "",
            }
        )
        return org.api_dump()

    @api.model
    def venue_list(self, city_id=None, limit=80, search=None):
        domain = [("company_id", "=", self.env.company.id), ("is_active", "=", True)]
        if city_id:
            domain.append(("city_id", "=", city_id))
        if search:
            domain.append(("name", "ilike", search.strip()))
        venues = self.env["vallheim.venue"].search(domain, limit=limit, order="city_id, name")
        return [v.api_dump() for v in venues]

    @api.model
    def venue_create(self, values):
        if not self._is_admin_or_wh():
            raise AccessError("Создавать площадки может директор или склад.")
        if not isinstance(values, dict):
            raise UserError("Неверный формат данных.")
        name = (values.get("name") or "").strip()
        city_id = values.get("city_id")
        if not name:
            raise UserError("Укажите название площадки.")
        if not city_id:
            raise UserError("Сначала выберите город.")
        city = self.env["vallheim.city"].browse(int(city_id))
        if not city.exists():
            raise UserError("Город не найден.")
        existing = self.env["vallheim.venue"].search(
            [("city_id", "=", city.id), ("name", "=ilike", name)],
            limit=1,
        )
        if existing:
            return existing.api_dump()
        venue = self.env["vallheim.venue"].create(
            {
                "name": name,
                "city_id": city.id,
                "venue_type": values.get("venue_type") or "tc",
                "notes": values.get("notes") or "",
            }
        )
        return venue.api_dump()

    @api.model
    def event_create(self, values):
        if not self.env.user.has_group("vallheim.group_admin") and not self.env.user.has_group(
            "base.group_system"
        ):
            raise AccessError("Создавать мероприятия может директор.")
        if not isinstance(values, dict):
            raise UserError("Неверный формат данных.")
        vals = {
            "date_from": values.get("date_from"),
            "date_to": values.get("date_to"),
            "recipient_id": values.get("recipient_id"),
            "table_count": values.get("table_count") or 1,
            "city_id": values.get("city_id"),
            "venue_id": values.get("venue_id"),
            "organizer_id": values.get("organizer_id") or False,
            "application_status": values.get("application_status") or "none",
            "rent_amount": values.get("rent_amount") or 0.0,
            "rent_paid_by": values.get("rent_paid_by") or "pending",
            "notes": values.get("notes") or "",
            "goods_share_percent": values.get("goods_share_percent") or 60.0,
            "card_fee_percent": (
                float(values["card_fee_percent"])
                if values.get("card_fee_percent") is not None
                else 0.0
            ),
        }
        if values.get("title_id"):
            vals["title_id"] = values["title_id"]
        elif values.get("title_name"):
            vals["title_name"] = (values["title_name"] or "").strip()
        else:
            raise UserError("Укажите название мероприятия.")
        if not vals.get("city_id"):
            raise UserError("Укажите город.")
        if not vals.get("venue_id"):
            raise UserError("Укажите площадку.")
        event = self.env["vallheim.event"].create(vals)
        return self.event_get(event.id)

    def _admin_product_dump(self, product):
        return {
            "id": product.id,
            "name": product.name or "",
            "code": product.default_code or "",
            "price": product.lst_price or 0.0,
        }

    def _gram_uom(self):
        Uom = self.env["uom.uom"].sudo()
        gram = (
            Uom.search([("name", "in", ["g", "г", "gram", "Gram"])], limit=1)
            or Uom.search([("name", "ilike", "gram")], limit=1)
            or Uom.search([("name", "ilike", "г")], limit=1)
        )
        if not gram:
            raise UserError("Нет единицы измерения «грамм».")
        return gram

    def _next_product_code(self):
        products = self.env["product.product"].sudo().with_context(active_test=False).search(
            [("default_code", "=like", "VH-%")]
        )
        best = 0
        for product in products:
            tail = (product.default_code or "")[3:]
            if tail.isdigit():
                best = max(best, int(tail))
        return f"VH-{best + 1:03d}"

    def _parse_price(self, raw):
        if isinstance(raw, (int, float)):
            price = float(raw)
        else:
            text = str(raw or "").strip().replace(" ", "").replace(",", ".")
            if not text:
                raise UserError("Укажите цену за грамм.")
            try:
                price = float(text)
            except ValueError as exc:
                raise UserError("Цена должна быть числом.") from exc
        if price < 0:
            raise UserError("Цена не может быть отрицательной.")
        return price

    @api.model
    def admin_product_list(self, search=None, limit=200):
        self._assert_director()
        domain = [("sale_ok", "=", True)]
        if search and str(search).strip():
            q = str(search).strip()
            domain = ["|", ("name", "ilike", q), ("default_code", "ilike", q)] + domain
        products = self.env["product.product"].search(domain, limit=int(limit or 200), order="default_code, name, id")
        return [self._admin_product_dump(p) for p in products]

    @api.model
    def admin_product_create(self, values):
        self._assert_director()
        if not isinstance(values, dict):
            raise UserError("Неверный формат данных.")
        name = (values.get("name") or "").strip()
        if not name:
            raise UserError("Укажите наименование.")
        price = self._parse_price(values.get("price"))
        gram = self._gram_uom()
        Product = self.env["product.product"].sudo().with_company(self.env.company)
        product = Product.create(
            {
                "name": name,
                "default_code": self._next_product_code(),
                "type": "consu",
                "is_storable": True,
                "uom_id": gram.id,
                "uom_po_id": gram.id,
                "list_price": price,
                "standard_price": price,
                "sale_ok": True,
                "purchase_ok": True,
                "tracking": "none",
            }
        )
        return self._admin_product_dump(product)

    _PROFILE_ROLES = {
        "seller": ("vallheim.group_seller", "Сотрудник"),
        "warehouse": ("vallheim.group_warehouse", "Склад"),
        "admin": ("vallheim.group_admin", "Директор"),
    }

    def _profile_role(self, user):
        if user.has_group("vallheim.group_admin") or user.has_group("base.group_system"):
            return "admin"
        if user.has_group("vallheim.group_warehouse"):
            return "warehouse"
        if user.has_group("vallheim.group_seller"):
            return "seller"
        return None

    def _profile_dump(self, user):
        role = self._profile_role(user)
        return {
            "id": user.id,
            "name": user.name,
            "login": user.login,
            "role": role,
            "role_label": self._PROFILE_ROLES.get(role, ("", ""))[1] if role else "",
        }

    @api.model
    def admin_profile_list(self, search=None, limit=80):
        self._assert_director()
        domain = [("share", "=", False), ("active", "=", True)]
        if search and str(search).strip():
            q = str(search).strip()
            domain += ["|", ("name", "ilike", q), ("login", "ilike", q)]
        users = self.env["res.users"].search(domain, limit=200, order="name, id")
        rows = []
        for user in users:
            if user.login in ("__system__", "public", "default"):
                continue
            if not self._profile_role(user):
                continue
            rows.append(self._profile_dump(user))
            if len(rows) >= int(limit or 80):
                break
        return rows

    @api.model
    def admin_profile_create(self, values):
        self._assert_director()
        if not isinstance(values, dict):
            raise UserError("Неверный формат данных.")
        name = (values.get("name") or "").strip()
        login = (values.get("login") or "").strip()
        password = values.get("password") or ""
        role = (values.get("role") or "seller").strip()
        if not name:
            raise UserError("Укажите имя.")
        if not login or any(ch.isspace() for ch in login):
            raise UserError("Логин — без пробелов.")
        if role not in self._PROFILE_ROLES:
            raise UserError("Роль: сотрудник, склад или директор.")
        if not isinstance(password, str) or len(password) < 4:
            raise UserError("Пароль — не короче 4 символов.")
        Users = self.env["res.users"].sudo().with_context(
            no_reset_password=True,
            tracking_disable=True,
        )
        if Users.with_context(active_test=False).search([("login", "=", login)], limit=1):
            raise UserError("Такой логин уже есть.")
        company = self.env.company
        g_user = self.env.ref("base.group_user")
        g_role = self.env.ref(self._PROFILE_ROLES[role][0])
        user = Users.create(
            {
                "name": name,
                "login": login,
                "password": password,
                "company_id": company.id,
                "company_ids": [Command.set([company.id])],
                "groups_id": [Command.set([g_user.id, g_role.id])],
            }
        )
        Emp = self.env["hr.employee"].sudo().with_context(tracking_disable=True)
        emp = Emp.search([("user_id", "=", user.id)], limit=1) or Emp.search(
            [("name", "=", name), ("user_id", "=", False), ("company_id", "=", company.id)],
            limit=1,
        )
        if emp:
            emp.write({"name": name, "user_id": user.id, "company_id": company.id})
        else:
            Emp.create({"name": name, "user_id": user.id, "company_id": company.id})
        return self._profile_dump(user)

    # name, login, password, role. Загружается при установке/обновлении модуля.
    _SEED_PROFILES = (
        ("Юлия Директор", "yulia", "yulika", "admin"),
        ("Тимур Сотрудник", "timur", "timurk", "seller"),
        ("Вадим Сотрудник", "vadim", "vadimk", "seller"),
        ("Настя Сотрудник", "nastya", "nastyk", "seller"),
        ("Арсений Индеец Сотрудник", "arseniy", "arsenj", "seller"),
    )
    _SEED_PRODUCTS = (
        ("Классика", 3.2),
        ("Трюфель", 3.6),
        ("Классика Прем", 5.5),
        ("Клубинка субл", 4.5),
        ("Вяленка Класс", 4.0),
        ("Вяленка Прем", 5.0),
        ("Мармелад 2.7", 2.7),
        ("Мармелад 1.65", 1.65),
        ("шанс", 0.55),
        ("шанс молочная", 0.65),
        ("шанс зебра", 0.65),
        ("шанс с кунж", 0.65),
        ("шанс с маком", 0.65),
        ("шанс шок с гр", 0.85),
        ("шанс шок", 0.65),
        ("класс с сем", 0.65),
        ("лен", 1.2),
        ("шанс арахис", 1.2),
        ("шанс мрамор", 1.2),
        ("тахин", 1.35),
        ("3 ореха", 2.3),
        ("тыква", 1.75),
        ("ирис", 1.0),
        ("джезерье", 1.65),
        ("щербет", 1.3),
        ("чай", 1.0),
        ("дражже", 1.0),
        ("зефир", 0.6),
        ("рахат лукум", 3.0),
        ("чуча", 1.65),
        ("коз тыква", 2.3),
        ("коз кунжут", 1.4),
        ("коз семечки", 1.15),
        ("леденец", 250.0),
        ("крафт", 7.0),
        ("майки", 4.0),
    )

    @api.model
    def seed_master_data(self):
        """Профили и номенклатура. Только при обновлении модуля, без дублей."""
        if not self.env.su:
            raise AccessError("Справочники загружаются при обновлении модуля.")
        company = self.env.company
        Users = self.env["res.users"].sudo().with_context(
            no_reset_password=True,
            tracking_disable=True,
            active_test=False,
        )
        Emp = self.env["hr.employee"].sudo().with_context(tracking_disable=True)
        g_user = self.env.ref("base.group_user")
        created_users = 0
        for name, login, password, role in self._SEED_PROFILES:
            user = Users.search([("login", "=", login)], limit=1)
            if not user:
                g_role = self.env.ref(self._PROFILE_ROLES[role][0])
                user = Users.create(
                    {
                        "name": name,
                        "login": login,
                        "password": password,
                        "company_id": company.id,
                        "company_ids": [Command.set([company.id])],
                        "groups_id": [Command.set([g_user.id, g_role.id])],
                    }
                )
                created_users += 1
            emp = Emp.search([("user_id", "=", user.id)], limit=1) or Emp.search(
                [("name", "=", name), ("user_id", "=", False), ("company_id", "=", company.id)],
                limit=1,
            )
            if emp:
                if emp.user_id != user or emp.company_id != company:
                    emp.write({"name": name, "user_id": user.id, "company_id": company.id})
            else:
                Emp.create({"name": name, "user_id": user.id, "company_id": company.id})

        gram = self.env.ref("uom.product_uom_gram", raise_if_not_found=False) or self._gram_uom()
        Product = self.env["product.product"].sudo().with_company(company).with_context(active_test=False)
        created_products = 0
        for index, (name, price) in enumerate(self._SEED_PRODUCTS, start=1):
            code = f"VH-{index:03d}"
            if Product.search([("default_code", "=", code)], limit=1):
                continue
            Product.create(
                {
                    "name": name,
                    "default_code": code,
                    "type": "consu",
                    "is_storable": True,
                    "uom_id": gram.id,
                    "uom_po_id": gram.id,
                    "list_price": price,
                    "standard_price": price,
                    "sale_ok": True,
                    "purchase_ok": True,
                    "tracking": "none",
                    "active": True,
                }
            )
            created_products += 1
        return {"users": created_users, "products": created_products}
