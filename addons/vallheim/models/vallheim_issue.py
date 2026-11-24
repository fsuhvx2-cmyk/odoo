from odoo import api, fields, models
from odoo.exceptions import UserError, ValidationError
from odoo.fields import Command

from .vallheim_pipeline import build_pipeline_html


class VallheimIssue(models.Model):
    """Выдача на мероприятие или возврат на склад: отпуск и приёмка — каждый этап двумя лицами."""

    _name = "vallheim.issue"
    _description = "Выдача и приёмка"
    _inherit = ["mail.thread", "mail.activity.mixin"]
    _order = "id desc"

    name = fields.Char(string="Номер", copy=False, readonly=True, default="/")
    company_id = fields.Many2one(
        "res.company",
        required=True,
        default=lambda self: self.env.company,
        index=True,
    )
    currency_id = fields.Many2one(
        "res.currency",
        string="Валюта",
        default=lambda self: self.env["vallheim.event"]._vallheim_rub_id(),
        required=True,
    )
    doc_kind = fields.Selection(
        [
            ("issue", "Выдача и приёмка"),
            ("return", "Возврат на склад"),
        ],
        default="issue",
        required=True,
        tracking=True,
        index=True,
        string="Тип",
    )
    event_id = fields.Many2one(
        "vallheim.event",
        string="Мероприятие",
        required=True,
        ondelete="restrict",
        index=True,
        tracking=True,
    )
    warehouse_id = fields.Many2one(
        "stock.warehouse",
        string="Склад",
        required=True,
        check_company=True,
    )
    location_src_id = fields.Many2one(
        "stock.location",
        string="Откуда",
        required=True,
        check_company=True,
    )
    location_dest_id = fields.Many2one(
        "stock.location",
        string="Куда",
        check_company=True,
    )
    issued_by_id = fields.Many2one(
        "res.users",
        string="Админ",
        default=lambda self: self.env.user,
        tracking=True,
    )
    employee_id = fields.Many2one(
        "hr.employee",
        string="Получатель",
        required=True,
        check_company=True,
        tracking=True,
    )
    state = fields.Selection(
        [
            ("draft", "Черновик"),
            ("issued", "Отпуск сверен"),
            ("matched", "Отпуск сверен"),
            ("done", "На площадке"),
            ("return_draft", "Приёмка"),
            ("return_issued", "Приёмка"),
            ("return_matched", "Приёмка сверена"),
            ("returned", "На складе"),
            ("cancel", "Отменено"),
        ],
        default="draft",
        required=True,
        tracking=True,
        index=True,
    )

    issue_admin_line_ids = fields.One2many(
        "vallheim.issue.line",
        "issue_id",
        string="Отпуск: админ",
        domain=[("phase", "=", "issue")],
        context={"default_phase": "issue"},
        copy=True,
    )
    issue_emp_line_ids = fields.One2many(
        "vallheim.issue.emp.line",
        "issue_id",
        string="Отпуск: сотрудник",
        domain=[("phase", "=", "issue")],
        context={"default_phase": "issue"},
        copy=False,
    )
    receive_admin_line_ids = fields.One2many(
        "vallheim.receive.admin.line",
        "issue_id",
        string="Приёмка: админ",
        domain=[("phase", "=", "issue")],
        context={"default_phase": "issue"},
        copy=False,
    )
    receive_emp_line_ids = fields.One2many(
        "vallheim.receive.line",
        "issue_id",
        string="Приёмка: сотрудник",
        domain=[("phase", "=", "issue")],
        context={"default_phase": "issue"},
        copy=False,
    )
    return_admin_line_ids = fields.One2many(
        "vallheim.issue.line",
        "issue_id",
        string="Возврат: админ",
        domain=[("phase", "=", "return")],
        context={"default_phase": "return"},
        copy=False,
    )
    return_emp_line_ids = fields.One2many(
        "vallheim.issue.emp.line",
        "issue_id",
        string="Возврат: сотрудник",
        domain=[("phase", "=", "return")],
        context={"default_phase": "return"},
        copy=False,
    )
    return_receive_admin_line_ids = fields.One2many(
        "vallheim.receive.admin.line",
        "issue_id",
        string="Возврат, приёмка: админ",
        domain=[("phase", "=", "return")],
        context={"default_phase": "return"},
        copy=False,
    )
    return_receive_emp_line_ids = fields.One2many(
        "vallheim.receive.line",
        "issue_id",
        string="Возврат, приёмка: сотрудник",
        domain=[("phase", "=", "return")],
        context={"default_phase": "return"},
        copy=False,
    )
    match_line_ids = fields.One2many("vallheim.issue.match", "issue_id", string="Сверки", copy=False)
    issue_match_ids = fields.One2many(
        "vallheim.issue.match",
        "issue_id",
        string="Сверка отпуска",
        domain=[("stage", "=", "issue")],
        copy=False,
    )
    receive_match_ids = fields.One2many(
        "vallheim.issue.match",
        "issue_id",
        string="Сверка приёмки",
        domain=[("stage", "=", "receive")],
        copy=False,
    )
    return_issue_match_ids = fields.One2many(
        "vallheim.issue.match",
        "issue_id",
        string="Сверка возврата (отпуск)",
        domain=[("stage", "=", "return_issue")],
        copy=False,
    )
    return_receive_match_ids = fields.One2many(
        "vallheim.issue.match",
        "issue_id",
        string="Сверка возврата (приёмка)",
        domain=[("stage", "=", "return_receive")],
        copy=False,
    )

    qty_issue_admin = fields.Float(string="Граммы, отпуск (админ)", compute="_compute_totals", store=True)
    qty_issue_emp = fields.Float(string="Граммы, отпуск (сотрудник)", compute="_compute_totals", store=True)
    qty_receive_admin = fields.Float(string="Граммы, приёмка (админ)", compute="_compute_totals", store=True)
    qty_receive_emp = fields.Float(string="Граммы, приёмка (сотрудник)", compute="_compute_totals", store=True)
    qty_issued_total = fields.Float(related="qty_issue_admin", string="Итого отпуск, г")
    qty_received_total = fields.Float(related="qty_receive_admin", string="Итого приёмка, г")
    amount_total = fields.Monetary(string="Сумма, ₽", compute="_compute_totals", store=True)
    amount_cost_total = fields.Monetary(string="Сумма закупа, ₽", compute="_compute_totals", store=True)
    amount_return_total = fields.Monetary(string="Сумма возврата, ₽", compute="_compute_totals", store=True)
    issue_match_ok = fields.Boolean(string="Отпуск сверен", compute="_compute_match_ok", store=True)
    receive_match_ok = fields.Boolean(string="Приёмка сверена", compute="_compute_match_ok", store=True)
    return_issue_match_ok = fields.Boolean(string="Возврат: отпуск сверен", compute="_compute_match_ok", store=True)
    return_receive_match_ok = fields.Boolean(string="Возврат: приёмка сверена", compute="_compute_match_ok", store=True)
    match_ok = fields.Boolean(string="Сверено", compute="_compute_match_ok", store=True)
    picking_id = fields.Many2one("stock.picking", string="Складской документ", copy=False, readonly=True)
    picking_return_id = fields.Many2one("stock.picking", string="Возврат на склад", copy=False, readonly=True)
    notes = fields.Text(string="Заметки")
    show_fill_plan = fields.Boolean(compute="_compute_pipeline")
    show_match_issue = fields.Boolean(compute="_compute_pipeline")
    show_match_receive = fields.Boolean(compute="_compute_pipeline")
    show_post_issue = fields.Boolean(compute="_compute_pipeline")
    show_start_receive = fields.Boolean(compute="_compute_pipeline")
    show_fill_return = fields.Boolean(compute="_compute_pipeline")
    show_match_return_issue = fields.Boolean(compute="_compute_pipeline")
    show_match_return_receive = fields.Boolean(compute="_compute_pipeline")
    show_post_return = fields.Boolean(compute="_compute_pipeline")
    enable_fill_plan = fields.Boolean(compute="_compute_pipeline")
    enable_match_issue = fields.Boolean(compute="_compute_pipeline")
    enable_match_receive = fields.Boolean(compute="_compute_pipeline")
    enable_post_issue = fields.Boolean(compute="_compute_pipeline")
    enable_fill_return = fields.Boolean(compute="_compute_pipeline")
    enable_match_return_issue = fields.Boolean(compute="_compute_pipeline")
    enable_match_return_receive = fields.Boolean(compute="_compute_pipeline")
    enable_post_return = fields.Boolean(compute="_compute_pipeline")
    pipeline_html = fields.Html(string="Пайплайн", compute="_compute_pipeline", sanitize=False)

    def init(self):
        super().init()
        self.env.cr.execute(
            """
            UPDATE vallheim_issue
               SET doc_kind = 'issue'
             WHERE doc_kind IS NULL
            """
        )
        self.env.cr.execute(
            """
            UPDATE vallheim_issue i
               SET currency_id = c.id
              FROM res_currency c
             WHERE c.name = 'RUB'
               AND (i.currency_id IS NULL OR i.currency_id != c.id)
            """
        )
        self.env.cr.execute(
            """
            UPDATE vallheim_issue
               SET state = 'returned'
             WHERE doc_kind = 'return'
               AND state = 'done'
            """
        )

    @api.model_create_multi
    def create(self, vals_list):
        for vals in vals_list:
            kind = vals.get("doc_kind") or "issue"
            if not vals.get("name") or vals.get("name") == "/":
                seq_code = "vallheim.return" if kind == "return" else "vallheim.issue"
                vals["name"] = self.env["ir.sequence"].next_by_code(seq_code) or "/"
            event = self.env["vallheim.event"]
            if vals.get("event_id"):
                event = event.browse(vals["event_id"])
                vals.setdefault("warehouse_id", event.warehouse_id.id)
                if event.recipient_id and not vals.get("employee_id"):
                    vals["employee_id"] = event.recipient_id.id
            warehouse = False
            if vals.get("warehouse_id"):
                warehouse = self.env["stock.warehouse"].browse(vals["warehouse_id"])
            if warehouse:
                if kind == "return":
                    if event and event.exists() and event.location_id:
                        vals.setdefault("location_src_id", event.location_id.id)
                    vals.setdefault("location_dest_id", warehouse.lot_stock_id.id)
                else:
                    vals.setdefault("location_src_id", warehouse.lot_stock_id.id)
                    if event and event.exists() and event.location_id:
                        vals.setdefault("location_dest_id", event.location_id.id)
        return super().create(vals_list)

    @api.onchange("event_id", "doc_kind")
    def _onchange_event_id(self):
        if not self.event_id:
            return
        self.warehouse_id = self.event_id.warehouse_id
        if self.event_id.recipient_id:
            self.employee_id = self.event_id.recipient_id
        if self.doc_kind == "return":
            self.location_src_id = self.event_id.location_id
            self.location_dest_id = self.event_id.warehouse_id.lot_stock_id
        else:
            self.location_src_id = self.event_id.warehouse_id.lot_stock_id
            self.location_dest_id = self.event_id.location_id

    @api.constrains("employee_id", "event_id")
    def _check_recipient(self):
        for rec in self:
            if rec.event_id.recipient_id and rec.employee_id != rec.event_id.recipient_id:
                raise ValidationError("Выдача и возврат только на получателя этого мероприятия.")

    @api.depends(
        "issue_admin_line_ids.qty",
        "issue_admin_line_ids.amount",
        "issue_admin_line_ids.amount_cost",
        "issue_emp_line_ids.qty",
        "return_emp_line_ids.qty",
        "return_admin_line_ids.qty",
        "return_admin_line_ids.amount",
        "return_admin_line_ids.amount_cost",
    )
    def _compute_totals(self):
        for rec in self:
            rec.qty_issue_admin = sum(rec.issue_admin_line_ids.mapped("qty"))
            rec.qty_issue_emp = sum(rec.issue_emp_line_ids.mapped("qty"))
            rec.qty_receive_admin = sum(rec.return_admin_line_ids.mapped("qty"))
            rec.qty_receive_emp = sum(rec.return_emp_line_ids.mapped("qty"))
            rec.amount_total = sum(rec.issue_admin_line_ids.mapped("amount"))
            rec.amount_cost_total = sum(rec.issue_admin_line_ids.mapped("amount_cost"))
            rec.amount_return_total = sum(rec.return_admin_line_ids.mapped("amount"))

    @api.depends("match_line_ids.status", "match_line_ids.stage")
    def _compute_match_ok(self):
        for rec in self:
            issue_rows = rec.match_line_ids.filtered(lambda l: l.stage == "issue")
            recv_rows = rec.match_line_ids.filtered(lambda l: l.stage == "receive")
            ret_issue = rec.match_line_ids.filtered(lambda l: l.stage == "return_issue")
            ret_recv = rec.match_line_ids.filtered(lambda l: l.stage == "return_receive")
            rec.issue_match_ok = bool(issue_rows) and all(l.status == "ok" for l in issue_rows)
            rec.receive_match_ok = bool(recv_rows) and all(l.status == "ok" for l in recv_rows)
            rec.return_issue_match_ok = bool(ret_issue) and all(l.status == "ok" for l in ret_issue)
            rec.return_receive_match_ok = bool(ret_recv) and all(l.status == "ok" for l in ret_recv)
            rec.match_ok = rec.issue_match_ok

    @api.depends("state", "event_id.status", "picking_id", "picking_return_id")
    def _compute_pipeline(self):
        steps = [
            ("issue", "Отпуск товара"),
            ("venue", "На площадку"),
            ("close", "Закрытие мероприятия"),
            ("receive", "Приёмка товара"),
        ]
        for rec in self:
            rec.show_fill_plan = False
            rec.show_match_issue = rec.state == "draft" or (
                rec.state in ("issued", "matched") and not rec.picking_id
            )
            rec.show_match_receive = False
            rec.show_post_issue = False
            rec.show_start_receive = rec.state == "done" and rec.event_id.status == "closed"
            rec.show_fill_return = False
            rec.show_match_return_issue = rec.state == "return_draft" or (
                rec.state in ("return_matched", "return_issued") and not rec.picking_return_id
            )
            rec.show_match_return_receive = False
            rec.show_post_return = False
            rec.enable_fill_plan = False
            rec.enable_match_issue = rec.show_match_issue
            rec.enable_match_receive = False
            rec.enable_post_issue = False
            rec.enable_fill_return = False
            rec.enable_match_return_issue = rec.show_match_return_issue
            rec.enable_match_return_receive = False
            rec.enable_post_return = False
            if rec.state == "cancel":
                rec.pipeline_html = False
            elif rec.state == "returned":
                rec.pipeline_html = build_pipeline_html(steps, None)
            elif rec.state in ("draft",):
                rec.pipeline_html = build_pipeline_html(steps, "issue")
            elif rec.state in ("issued", "matched"):
                rec.pipeline_html = build_pipeline_html(steps, "venue")
            elif rec.state == "done" and rec.event_id.status != "closed":
                rec.pipeline_html = build_pipeline_html(steps, "close")
            else:
                rec.pipeline_html = build_pipeline_html(steps, "receive")


    def action_fill_from_plan(self):
        for rec in self:
            if rec.state != "draft":
                raise UserError("План можно подтянуть только в черновике.")
            if not rec.event_id.shipment_plan_ids:
                raise UserError("У мероприятия нет плана отгрузки.")
            rec.issue_admin_line_ids.unlink()
            rec.issue_admin_line_ids = [
                Command.create(
                    {
                        "phase": "issue",
                        "product_id": plan.product_id.id,
                        "qty": plan.quantity,
                        "unit_price": plan.retail_price or plan.product_id.lst_price,
                        "cost_price": plan.purchase_price or plan.product_id.standard_price,
                    }
                )
                for plan in rec.event_id.shipment_plan_ids
            ]

    def _issued_price_map(self):
        self.ensure_one()
        qty = {}
        retail = {}
        cost = {}
        for line in self.issue_admin_line_ids:
            pid = line.product_id.id
            qty[pid] = qty.get(pid, 0.0) + line.qty
            retail[pid] = retail.get(pid, 0.0) + line.amount
            cost[pid] = cost.get(pid, 0.0) + line.amount_cost
        result = {}
        for pid, q in qty.items():
            if q:
                result[pid] = (retail[pid] / q, cost[pid] / q)
        return result

    def action_start_return(self):
        for rec in self:
            if rec.state == "returned":
                continue
            if rec.state in ("return_draft", "return_issued", "return_matched"):
                continue
            if rec.state != "done":
                raise UserError("Приёмка — после проведения отпуска на площадку.")
            if rec.event_id.status != "closed":
                raise UserError("Приёмка товара — после закрытия мероприятия.")
            rec.state = "return_draft"

    def action_fill_from_event_stock(self):
        for rec in self:
            if rec.state not in ("done", "return_draft"):
                raise UserError("Остатки площадки подтягиваются в приёмку.")
            location = rec.event_id.location_id
            if not location:
                raise UserError("У мероприятия нет локации на площадке.")
            quants = self.env["stock.quant"].search(
                [("location_id", "=", location.id), ("quantity", ">", 0)]
            )
            rec.return_admin_line_ids.unlink()
            prices = rec._issued_price_map()
            commands = []
            for quant in quants:
                commands.append(
                    Command.create(
                        {
                            "phase": "return",
                            "product_id": quant.product_id.id,
                            "qty": quant.quantity,
                            "unit_price": (
                                prices.get(quant.product_id.id, (quant.product_id.lst_price, 0.0))[0]
                                or quant.product_id.lst_price
                            ),
                            "cost_price": (
                                prices.get(quant.product_id.id, (0.0, quant.product_id.standard_price))[1]
                                or quant.product_id.standard_price
                            ),
                        }
                    )
                )
            rec.return_admin_line_ids = commands

    def _assert_emp_photos(self, lines, label):
        if any(line.qty <= 0 for line in lines):
            raise UserError(f"Граммы в «{label}» должны быть больше нуля.")
        if lines.filtered(lambda l: not l.photo):
            raise UserError(f"У каждой строки сотрудника в «{label}» должно быть фото.")

    def _assert_admin_qty(self, lines, label):
        if not lines:
            raise UserError(f"Админ должен внести строки: {label} (наименование + количество).")
        if any(line.qty <= 0 for line in lines):
            raise UserError(f"Граммы админа в «{label}» должны быть больше нуля.")

    def action_match_issue(self):
        """Сверка отпуска: админ ↔ сотрудник, затем товар сразу уходит на площадку."""
        for rec in self:
            if rec.state in ("issued", "matched") and rec.issue_match_ok and not rec.picking_id:
                rec._post_to_venue()
                continue
            if rec.state != "draft":
                raise UserError("Сверка отпуска доступна в черновике.")
            rec._assert_admin_qty(rec.issue_admin_line_ids, "отпуск")
            if not rec.issue_emp_line_ids:
                raise UserError("Сотрудник должен внести отпуск: наименование, количество, фото.")
            rec._assert_emp_photos(rec.issue_emp_line_ids, "отпуск")
            rec._rebuild_match("issue", rec.issue_admin_line_ids, rec.issue_emp_line_ids)
            rec.invalidate_recordset(["issue_match_ok", "match_ok"])
            if not rec.issue_match_ok:
                rec.message_post(body=rec._match_fail_message("issue", "Отпуск"))
                continue
            rec.issued_by_id = self.env.user
            rec._post_to_venue()

    def action_match_receive(self):
        """Сверка приёмки: админ ↔ сотрудник, построчно."""
        for rec in self:
            if rec.state != "issued":
                raise UserError("Сначала сведите отпуск.")
            rec._assert_admin_qty(rec.receive_admin_line_ids, "приёмка")
            if not rec.receive_emp_line_ids:
                raise UserError("Сотрудник должен внести приёмку: наименование, количество, фото.")
            rec._assert_emp_photos(rec.receive_emp_line_ids, "приёмка")
            rec._rebuild_match("receive", rec.receive_admin_line_ids, rec.receive_emp_line_ids)
            rec.invalidate_recordset(["receive_match_ok", "match_ok"])
            if not rec.receive_match_ok:
                rec.message_post(
                    body="Приёмка не сверена: есть расхождения по строкам. "
                    "Совпадение только итогов недостаточно."
                )
                continue
            rec.state = "matched"

    def action_match_return_issue(self):
        for rec in self:
            if rec.state in ("return_matched", "return_issued") and rec.return_issue_match_ok:
                rec._post_to_warehouse()
                continue
            if rec.state not in ("return_draft", "return_issued"):
                raise UserError("Сначала начните приёмку после закрытия мероприятия.")
            rec._assert_admin_qty(rec.return_admin_line_ids, "приёмка")
            if not rec.return_emp_line_ids:
                raise UserError("Сотрудник должен внести приёмку: наименование, граммы, фото.")
            rec._assert_emp_photos(rec.return_emp_line_ids, "приёмка")
            rec._rebuild_match("return_issue", rec.return_admin_line_ids, rec.return_emp_line_ids)
            rec.invalidate_recordset(["return_issue_match_ok"])
            if not rec.return_issue_match_ok:
                rec.message_post(body=rec._match_fail_message("return_issue", "Приёмка"))
                continue
            rec._post_to_warehouse()

    def action_match_return_receive(self):
        for rec in self:
            if rec.state not in ("return_issued", "return_matched"):
                raise UserError("Сначала сведите отпуск возврата.")
            rec._assert_admin_qty(rec.return_receive_admin_line_ids, "возврат, приёмка")
            if not rec.return_receive_emp_line_ids:
                raise UserError("Сотрудник должен внести приёмку возврата: наименование, граммы, фото.")
            rec._assert_emp_photos(rec.return_receive_emp_line_ids, "приёмка возврата")
            rec._rebuild_match(
                "return_receive", rec.return_receive_admin_line_ids, rec.return_receive_emp_line_ids
            )
            rec.invalidate_recordset(["return_receive_match_ok"])
            if not rec.return_receive_match_ok:
                rec.message_post(body="Возврат (приёмка) не сверен: есть расхождения по строкам.")
                continue
            rec.state = "return_matched"

    def _qty_close(self, a, b):
        return abs((a or 0.0) - (b or 0.0)) <= 0.001

    def _rebuild_match(self, stage, admin_lines, emp_lines):
        """Построчная сверка: одинаковые наименования с разным весом — разные строки, без суммирования."""
        self.ensure_one()
        self.match_line_ids.filtered(lambda l: l.stage == stage).unlink()
        admin = list(admin_lines)
        emp = list(emp_lines)
        used_emp = set()
        commands = []

        def row(product, qty_a, qty_e, status):
            return Command.create(
                {
                    "stage": stage,
                    "product_id": product.id,
                    "product_name": product.display_name,
                    "qty_admin": qty_a,
                    "qty_employee": qty_e,
                    "qty_diff": (qty_e or 0.0) - (qty_a or 0.0),
                    "status": status,
                }
            )

        for admin_line in admin:
            found = None
            for emp_line in emp:
                if emp_line.id in used_emp:
                    continue
                if emp_line.product_id.id != admin_line.product_id.id:
                    continue
                if self._qty_close(emp_line.qty, admin_line.qty):
                    found = emp_line
                    break
            if found:
                used_emp.add(found.id)
                commands.append(row(admin_line.product_id, admin_line.qty, found.qty, "ok"))
            else:
                commands.append(row(admin_line.product_id, admin_line.qty, 0.0, "missing"))

        for emp_line in emp:
            if emp_line.id in used_emp:
                continue
            commands.append(row(emp_line.product_id, 0.0, emp_line.qty, "extra"))

        if commands:
            self.write({"match_line_ids": commands})

    def _match_fail_message(self, stage, label):
        rows = self.match_line_ids.filtered(lambda l: l.stage == stage and l.status != "ok")
        parts = []
        for row in rows[:8]:
            if row.status == "missing":
                parts.append(f"{row.product_name} {int(row.qty_admin)} г — нет у сотрудника")
            elif row.status == "extra":
                parts.append(f"{row.product_name} {int(row.qty_employee)} г — нет у склада")
            else:
                parts.append(
                    f"{row.product_name}: склад {int(row.qty_admin)} г ≠ сотрудник {int(row.qty_employee)} г"
                )
        extra = f" и ещё {len(rows) - 8}" if len(rows) > 8 else ""
        detail = "; ".join(parts) + extra
        return f"{label} не сверена: строки не суммируются. {detail}"

    def _validate_picking(self, picking):
        validate = picking.with_context(skip_backorder=True, skip_sms=True).button_validate()
        if isinstance(validate, dict) and validate.get("res_model"):
            wiz = self.env[validate["res_model"]].with_context(**validate.get("context", {})).create({})
            if hasattr(wiz, "process"):
                wiz.process()
            elif hasattr(wiz, "button_validate"):
                wiz.button_validate()

    def _post_to_venue(self):
        self.ensure_one()
        self.event_id._ensure_event_location()
        self._apply_locations()
        picking = self._create_stock_picking()
        self.picking_id = picking.id
        self._validate_picking(picking)
        self.state = "done"
        if not self.event_id.shipment_posted_at:
            self.event_id.shipment_posted_at = fields.Datetime.now()

    def _post_to_warehouse(self):
        self.ensure_one()
        warehouse = self.warehouse_id or self.event_id.warehouse_id
        self.location_src_id = self.event_id.location_id
        self.location_dest_id = warehouse.lot_stock_id
        picking = self._create_stock_picking(return_move=True)
        self.picking_return_id = picking.id
        self._validate_picking(picking)
        self.state = "returned"

    def action_done(self):
        for rec in self:
            if rec.state not in ("draft", "issued", "matched"):
                raise UserError("Сначала сведите отпуск.")
            if rec.state == "draft" or not rec.issue_match_ok:
                raise UserError("Нельзя провести на площадку: отпуск не сверен по строкам.")
            rec._post_to_venue()

    def action_post_return(self):
        for rec in self:
            if rec.state not in ("return_draft", "return_matched", "return_issued"):
                raise UserError("Сначала сведите приёмку.")
            if not rec.return_issue_match_ok:
                raise UserError("Нельзя провести приёмку: есть расхождения по строкам.")
            rec._post_to_warehouse()

    def action_cancel(self):
        for rec in self:
            if rec.state in ("done", "returned"):
                raise UserError("Проведённый документ нельзя отменить.")
            rec.state = "cancel"

    def action_draft(self):
        for rec in self:
            if rec.state not in ("issued", "matched"):
                raise UserError("В черновик можно вернуть только до проведения на площадку.")
            rec.match_line_ids.filtered(lambda l: l.stage in ("issue", "receive")).unlink()
            rec.state = "draft"

    def _apply_locations(self):
        self.ensure_one()
        warehouse = self.warehouse_id or self.event_id.warehouse_id
        event_loc = self.event_id.location_id
        self.location_src_id = warehouse.lot_stock_id
        self.location_dest_id = event_loc

    def _create_stock_picking(self, return_move=False):
        self.ensure_one()
        picking_type = self.warehouse_id.int_type_id
        if not picking_type:
            raise UserError("У склада нет типа внутренних перемещений.")
        lines = self.return_admin_line_ids if return_move else self.issue_admin_line_ids
        src = self.location_src_id.id
        dest = self.location_dest_id.id
        moves = [
            Command.create(
                {
                    "name": line.product_id.display_name,
                    "product_id": line.product_id.id,
                    "product_uom_qty": line.qty,
                    "product_uom": line.product_id.uom_id.id,
                    "location_id": src,
                    "location_dest_id": dest,
                    "quantity": line.qty,
                }
            )
            for line in lines
        ]
        picking = self.env["stock.picking"].create(
            {
                "picking_type_id": picking_type.id,
                "location_id": src,
                "location_dest_id": dest,
                "origin": self.name,
                "company_id": self.company_id.id,
                "vallheim_event_id": self.event_id.id,
                "vallheim_kind": "return_from_event" if return_move else "shipment_to_event",
                "vallheim_issue_id": self.id,
                "move_ids": moves,
            }
        )
        picking.action_confirm()
        picking.action_assign()
        for move in picking.move_ids:
            move.quantity = move.product_uom_qty
        return picking

    def api_dump(self):
        self.ensure_one()
        return {
            "id": self.id,
            "name": self.name,
            "doc_kind": self.doc_kind,
            "event_id": self.event_id.id,
            "employee_id": self.employee_id.id,
            "employee_name": self.employee_id.name,
            "state": self.state,
            "qty_issue_admin": self.qty_issue_admin,
            "qty_receive_admin": self.qty_receive_admin,
            "amount_total": self.amount_total or 0.0,
            "amount_cost_total": self.amount_cost_total or 0.0,
            "issue_match_ok": self.issue_match_ok,
            "receive_match_ok": self.receive_match_ok,
            "lines": [
                {
                    "product_id": line.product_id.id,
                    "product_name": line.product_id.display_name,
                    "qty": line.qty,
                    "unit_price": line.unit_price or 0.0,
                    "cost_price": line.cost_price or 0.0,
                    "amount": line.amount or 0.0,
                    "amount_cost": line.amount_cost or 0.0,
                }
                for line in self.issue_admin_line_ids
            ],
        }


class VallheimQtyConstraintMixin(models.AbstractModel):
    _name = "vallheim.qty.mixin"
    _description = "Проверка количества"

    def init(self):
        super().init()
        if getattr(self, "_abstract", False):
            return
        table = self._table
        self.env.cr.execute(
            f"""
            UPDATE {table} l
               SET phase = 'return'
              FROM vallheim_issue i
             WHERE l.issue_id = i.id
               AND i.doc_kind = 'return'
            """
        )

    @api.constrains("qty")
    def _check_qty(self):
        for rec in self:
            if rec.qty < 0:
                raise ValidationError("Граммы не могут быть отрицательными.")


class VallheimIssueLine(models.Model):
    _name = "vallheim.issue.line"
    _inherit = ["vallheim.qty.mixin"]
    _description = "Отпуск: админ"
    _order = "id"

    issue_id = fields.Many2one("vallheim.issue", required=True, ondelete="cascade", index=True)
    phase = fields.Selection(
        [("issue", "Выдача"), ("return", "Возврат")],
        default="issue",
        required=True,
        index=True,
    )
    product_id = fields.Many2one("product.product", string="Наименование", required=True, ondelete="restrict")
    qty = fields.Float(string="Граммы, г", required=True, default=1.0)
    unit_price = fields.Float(string="Цена за г, ₽")
    cost_price = fields.Float(string="Закуп за г, ₽")
    currency_id = fields.Many2one(related="issue_id.currency_id")
    amount = fields.Monetary(string="Сумма, ₽", compute="_compute_amount", store=True, currency_field="currency_id")
    amount_cost = fields.Monetary(string="Сумма закупа, ₽", compute="_compute_amount", store=True, currency_field="currency_id")
    company_id = fields.Many2one(related="issue_id.company_id", store=True)

    @api.depends("qty", "unit_price", "cost_price")
    def _compute_amount(self):
        for rec in self:
            rec.amount = rec.qty * (rec.unit_price or 0.0)
            rec.amount_cost = rec.qty * (rec.cost_price or 0.0)

    @api.onchange("product_id")
    def _onchange_product(self):
        if self.product_id:
            self.unit_price = self.product_id.lst_price
            self.cost_price = self.product_id.standard_price


class VallheimIssueEmpLine(models.Model):
    _name = "vallheim.issue.emp.line"
    _inherit = ["vallheim.qty.mixin"]
    _description = "Отпуск: сотрудник"
    _order = "id"

    issue_id = fields.Many2one("vallheim.issue", required=True, ondelete="cascade", index=True)
    phase = fields.Selection(
        [("issue", "Выдача"), ("return", "Возврат")],
        default="issue",
        required=True,
        index=True,
    )
    product_id = fields.Many2one("product.product", string="Наименование", required=True, ondelete="restrict")
    qty = fields.Float(string="Граммы, г", required=True, default=1.0)
    photo = fields.Binary(string="Фото", attachment=True)
    photo_filename = fields.Char(string="Имя файла фото")
    notes = fields.Char(string="Заметка")
    company_id = fields.Many2one(related="issue_id.company_id", store=True)


class VallheimReceiveAdminLine(models.Model):
    _name = "vallheim.receive.admin.line"
    _inherit = ["vallheim.qty.mixin"]
    _description = "Приёмка: админ"
    _order = "id"

    issue_id = fields.Many2one("vallheim.issue", required=True, ondelete="cascade", index=True)
    phase = fields.Selection(
        [("issue", "Выдача"), ("return", "Возврат")],
        default="issue",
        required=True,
        index=True,
    )
    product_id = fields.Many2one("product.product", string="Наименование", required=True, ondelete="restrict")
    qty = fields.Float(string="Граммы, г", required=True, default=1.0)
    company_id = fields.Many2one(related="issue_id.company_id", store=True)


class VallheimReceiveLine(models.Model):
    _name = "vallheim.receive.line"
    _inherit = ["vallheim.qty.mixin"]
    _description = "Приёмка: сотрудник"
    _order = "id"

    issue_id = fields.Many2one("vallheim.issue", required=True, ondelete="cascade", index=True)
    phase = fields.Selection(
        [("issue", "Выдача"), ("return", "Возврат")],
        default="issue",
        required=True,
        index=True,
    )
    product_id = fields.Many2one("product.product", string="Наименование", required=True, ondelete="restrict")
    qty = fields.Float(string="Граммы, г", required=True, default=1.0)
    photo = fields.Binary(string="Фото", attachment=True)
    photo_filename = fields.Char(string="Имя файла фото")
    notes = fields.Char(string="Заметка")
    company_id = fields.Many2one(related="issue_id.company_id", store=True)


class VallheimIssueMatch(models.Model):
    _name = "vallheim.issue.match"
    _description = "Строка сверки (админ ↔ сотрудник)"
    _order = "stage, status, id"

    issue_id = fields.Many2one("vallheim.issue", required=True, ondelete="cascade", index=True)
    stage = fields.Selection(
        [("issue", "Отпуск"), ("receive", "Приёмка"), ("return_issue", "Возврат: отпуск"), ("return_receive", "Возврат: приёмка")],
        required=True,
        index=True,
    )
    product_id = fields.Many2one("product.product", string="Товар", required=True, ondelete="restrict")
    product_name = fields.Char(string="Наименование")
    qty_admin = fields.Float(string="Админ, г")
    qty_employee = fields.Float(string="Сотрудник, г")
    qty_diff = fields.Float(string="Разница, г")
    status = fields.Selection(
        [
            ("ok", "Ок"),
            ("mismatch", "Расхождение"),
            ("missing", "Нет у сотрудника"),
            ("extra", "Лишнее у сотрудника"),
        ],
        required=True,
        string="Статус",
    )
    company_id = fields.Many2one(related="issue_id.company_id", store=True)
