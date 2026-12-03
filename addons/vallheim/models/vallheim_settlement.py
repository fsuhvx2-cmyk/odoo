from odoo import api, fields, models
from odoo.exceptions import UserError, ValidationError
from odoo.fields import Command


class VallheimSettlement(models.Model):
    _name = "vallheim.settlement"
    _description = "Расчёт с получателем по мероприятию"
    _order = "id desc"

    event_id = fields.Many2one("vallheim.event", required=True, ondelete="cascade", index=True)
    company_id = fields.Many2one(related="event_id.company_id", store=True)
    currency_id = fields.Many2one(related="event_id.currency_id")
    turnover_basis = fields.Monetary(string="ТО (отпуск − после)", readonly=True)
    share_percent = fields.Float(string="Доля ТО к расчёту, %", default=60.0)
    cash_total = fields.Monetary(string="Касса", readonly=True)
    markup_plus = fields.Monetary(string="Плюс (касса − ТО)", readonly=True)
    goods_due = fields.Monetary(string="К расчёту (ТО × доля)", readonly=True)
    rent_in_due = fields.Monetary(string="Аренда в расчёте", readonly=True)
    card_fee_in_due = fields.Monetary(string="Комиссия терминала", readonly=True)
    director_due = fields.Monetary(string="Итого директору", readonly=True)
    total_payout = fields.Monetary(string="Заработок сотрудника", compute="_compute_total", store=True)
    status = fields.Selection(
        [("draft", "Черновик"), ("finalized", "Проведён")],
        default="draft",
        required=True,
    )
    notes = fields.Text()
    line_ids = fields.One2many("vallheim.settlement.line", "settlement_id", string="Строки")

    _sql_constraints = [
        (
            "vallheim_settlement_event_uniq",
            "unique(event_id)",
            "Расчёт по этом мероприятии уже создан.",
        ),
    ]

    @api.depends("line_ids.payout_amount")
    def _compute_total(self):
        for rec in self:
            rec.total_payout = sum(rec.line_ids.mapped("payout_amount"))

    @api.constrains("share_percent")
    def _check_share(self):
        for rec in self:
            if rec.share_percent < 0 or rec.share_percent > 100:
                raise ValidationError("Доля от ТО не может превышать 100%.")

    def action_recompute_lines(self):
        for rec in self:
            if rec.status == "finalized":
                raise UserError("Проведённый расчёт нельзя пересчитать.")
            rec._rebuild_lines()

    def _rebuild_lines(self):
        self.ensure_one()
        event = self.event_id
        event._compute_pl()
        self.turnover_basis = event.turnover
        self.cash_total = event.cash_total
        self.markup_plus = event.markup_plus
        rate = (self.share_percent or event.goods_share_percent or 60.0) / 100.0
        self.goods_due = (self.turnover_basis or 0.0) * rate
        self.rent_in_due = (event.rent_amount or 0.0) if event.rent_paid_by not in ("employee", "free") else 0.0
        self.card_fee_in_due = (event.amount_card or 0.0) * ((event.card_fee_percent or 0.0) / 100.0)
        self.director_due = (self.goods_due or 0.0) + (self.rent_in_due or 0.0) + (self.card_fee_in_due or 0.0)
        payout = (self.cash_total or 0.0) - (self.director_due or 0.0)
        employees = event.recipient_id
        self.line_ids.unlink()
        if not employees:
            return
        share = round(payout / len(employees), 2)
        remainder = round(payout - share * (len(employees) - 1), 2)
        commands = []
        for i, emp in enumerate(employees):
            commands.append(
                Command.create(
                    {
                        "employee_id": emp.id,
                        "payout_amount": remainder if i == 0 else share,
                    }
                )
            )
        self.line_ids = commands

    def action_finalize(self):
        for rec in self:
            if rec.status == "finalized":
                continue
            if not rec.line_ids:
                rec._rebuild_lines()
            rec.status = "finalized"

    @api.model
    def api_preview(self, event_id, share_percent=60.0):
        event = self.env["vallheim.event"].browse(event_id)
        event.check_access("read")
        if not event.exists():
            raise UserError("Мероприятие не найдено.")
        if share_percent > 100:
            raise UserError("Доля от ТО не может превышать 100%.")
        existing = self.search([("event_id", "=", event.id)], limit=1)
        if existing and existing.status == "finalized":
            dump = existing.api_dump()
            dump["event_name"] = event.event_label()
            dump["warning"] = None if existing.line_ids else "no_recipient"
            return dump
        event._compute_pl()
        turnover = event.turnover or 0.0
        cash = event.cash_total or 0.0
        percent = share_percent
        if existing:
            percent = existing.share_percent or percent
        goods_due = turnover * percent / 100.0
        rent_in_due = (event.rent_amount or 0.0) if event.rent_paid_by not in ("employee", "free") else 0.0
        card_fee_in_due = (event.amount_card or 0.0) * ((event.card_fee_percent or 0.0) / 100.0)
        director_due = goods_due + rent_in_due + card_fee_in_due
        payout = cash - director_due
        employees = event.recipient_id
        lines = []
        if employees:
            share = round(payout / len(employees), 2)
            remainder = round(payout - share * (len(employees) - 1), 2)
            for i, emp in enumerate(employees):
                lines.append(
                    {
                        "employee_id": emp.id,
                        "employee_name": emp.name,
                        "payout_amount": remainder if i == 0 else share,
                    }
                )
        return {
            "event_id": event.id,
            "event_name": event.event_label(),
            "turnover_basis": turnover,
            "cash_total": cash,
            "markup_plus": event.markup_plus or 0.0,
            "share_percent": percent,
            "card_fee_percent": event.card_fee_percent or 0.0,
            "goods_due": goods_due,
            "rent_in_due": rent_in_due,
            "card_fee_in_due": card_fee_in_due,
            "director_due": director_due,
            "total_payout": payout if employees else 0.0,
            "status": existing.status if existing else "draft",
            "lines": lines,
            "warning": None if employees else "no_recipient",
        }

    def api_dump(self):
        self.ensure_one()
        return {
            "id": self.id,
            "event_id": self.event_id.id,
            "event_name": self.event_id.event_label(),
            "turnover_basis": self.turnover_basis or 0.0,
            "cash_total": self.cash_total or 0.0,
            "markup_plus": self.markup_plus or 0.0,
            "share_percent": self.share_percent,
            "card_fee_percent": self.event_id.card_fee_percent or 0.0,
            "goods_due": self.goods_due or 0.0,
            "rent_in_due": self.rent_in_due or 0.0,
            "card_fee_in_due": self.card_fee_in_due or 0.0,
            "director_due": self.director_due or 0.0,
            "total_payout": self.total_payout or 0.0,
            "status": self.status,
            "notes": self.notes or "",
            "lines": [l.api_dump() for l in self.line_ids],
            "warning": None if self.line_ids else "no_recipient",
        }


class VallheimSettlementLine(models.Model):
    _name = "vallheim.settlement.line"
    _description = "Строка расчёта с сотрудником"

    settlement_id = fields.Many2one("vallheim.settlement", required=True, ondelete="cascade")
    employee_id = fields.Many2one("hr.employee", required=True, ondelete="restrict")
    payout_amount = fields.Monetary(string="Выплата")
    notes = fields.Char()
    company_id = fields.Many2one(related="settlement_id.company_id", store=True)
    currency_id = fields.Many2one(related="settlement_id.currency_id")

    _sql_constraints = [
        (
            "vallheim_settlement_line_emp_uniq",
            "unique(settlement_id, employee_id)",
            "Сотрудник уже есть в расчёте.",
        ),
    ]

    def api_dump(self):
        self.ensure_one()
        return {
            "employee_id": self.employee_id.id,
            "employee_name": self.employee_id.name,
            "payout_amount": self.payout_amount or 0.0,
            "notes": self.notes or "",
        }
