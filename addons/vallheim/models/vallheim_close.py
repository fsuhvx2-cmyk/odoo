from odoo import api, fields, models
from odoo.exceptions import UserError, ValidationError


class VallheimDailyClose(models.Model):
    _name = "vallheim.daily.close"
    _description = "Закрытие торгового дня (ТО)"
    _order = "report_date desc, id desc"

    event_id = fields.Many2one("vallheim.event", required=True, ondelete="cascade", index=True)
    report_date = fields.Date(string="Дата", required=True, default=fields.Date.context_today)
    amount_cash = fields.Monetary(string="Нал")
    amount_card = fields.Monetary(string="Карта")
    amount_transfer = fields.Monetary(string="Перевод")
    turnover = fields.Monetary(string="ТО", compute="_compute_turnover", store=True)
    notes = fields.Text(string="Заметки")
    company_id = fields.Many2one(related="event_id.company_id", store=True)
    currency_id = fields.Many2one(related="event_id.currency_id")

    _sql_constraints = [
        (
            "vallheim_daily_close_event_date_uniq",
            "unique(event_id, report_date)",
            "На эту дату закрытие дня уже есть.",
        ),
    ]

    @api.depends("amount_cash", "amount_card", "amount_transfer")
    def _compute_turnover(self):
        for rec in self:
            rec.turnover = (rec.amount_cash or 0.0) + (rec.amount_card or 0.0) + (rec.amount_transfer or 0.0)

    @api.constrains("event_id")
    def _check_event_active(self):
        for rec in self:
            if rec.event_id.status not in ("active",):
                raise ValidationError("Закрытие дня доступно только для мероприятия в статусе «Идёт».")

    @api.constrains("report_date", "event_id")
    def _check_report_date(self):
        for rec in self:
            ev = rec.event_id
            if rec.report_date and ev.date_from and ev.date_to:
                if rec.report_date < ev.date_from or rec.report_date > ev.date_to:
                    raise ValidationError("Дата закрытия дня должна быть внутри периода мероприятия.")

    @api.model_create_multi
    def create(self, vals_list):
        records = super().create(vals_list)
        for rec in records:
            if rec.event_id.status != "active":
                raise UserError("Закрытие дня доступно только для мероприятия в статусе «Идёт».")
        return records

    def api_dump(self):
        self.ensure_one()
        return {
            "id": self.id,
            "event_id": self.event_id.id,
            "report_date": str(self.report_date) if self.report_date else None,
            "amount_cash": self.amount_cash or 0.0,
            "amount_card": self.amount_card or 0.0,
            "amount_transfer": self.amount_transfer or 0.0,
            "turnover": self.turnover or 0.0,
            "notes": self.notes or "",
        }


class VallheimProductClose(models.Model):
    _name = "vallheim.product.close"
    _description = "Закрытие мероприятия по SKU"
    _order = "id"

    event_id = fields.Many2one("vallheim.event", required=True, ondelete="cascade", index=True)
    product_id = fields.Many2one("product.product", required=True, ondelete="restrict")
    qty_sold = fields.Float(string="Продано")
    qty_tasting = fields.Float(string="Дегустация")
    qty_loss = fields.Float(string="Потери")
    qty_other = fields.Float(string="Прочее")
    employee_id = fields.Many2one(
        "hr.employee",
        string="На сотрудника",
        help="Списание дегустации / потерь на сотрудника.",
        check_company=True,
    )
    notes = fields.Text()
    company_id = fields.Many2one(related="event_id.company_id", store=True)

    _sql_constraints = [
        (
            "vallheim_product_close_event_product_uniq",
            "unique(event_id, product_id)",
            "По этому товару закрытие уже внесено.",
        ),
    ]

    @api.constrains("qty_sold", "qty_tasting", "qty_loss", "qty_other")
    def _check_qty(self):
        for rec in self:
            for fname in ("qty_sold", "qty_tasting", "qty_loss", "qty_other"):
                if rec[fname] < 0:
                    raise ValidationError("Количество не может быть отрицательным.")

    def api_dump(self):
        self.ensure_one()
        cost = self.event_id._product_cost(self.product_id)
        return {
            "id": self.id,
            "product_id": self.product_id.id,
            "product_name": self.product_id.display_name,
            "sku": self.product_id.default_code or "",
            "qty_sold": self.qty_sold,
            "qty_tasting": self.qty_tasting,
            "qty_loss": self.qty_loss,
            "qty_other": self.qty_other,
            "employee_id": self.employee_id.id or None,
            "unit_cost": cost,
            "notes": self.notes or "",
        }


class VallheimEventExpense(models.Model):
    _name = "vallheim.event.expense"
    _description = "Расход мероприятия"
    _order = "document_date, id"

    event_id = fields.Many2one("vallheim.event", required=True, ondelete="cascade", index=True)
    amount = fields.Monetary(required=True)
    category = fields.Selection(
        [
            ("transport", "Дорога"),
            ("food", "Питание"),
            ("packaging", "Упаковка"),
            ("other", "Прочее"),
        ],
        default="other",
        required=True,
        string="Категория",
    )
    description = fields.Char(string="Описание")
    document_date = fields.Date(string="Дата", required=True, default=fields.Date.context_today)
    company_id = fields.Many2one(related="event_id.company_id", store=True)
    currency_id = fields.Many2one(related="event_id.currency_id")

    @api.constrains("amount")
    def _check_amount(self):
        for rec in self:
            if rec.amount <= 0:
                raise ValidationError("Сумма расхода должна быть больше нуля.")

    def api_dump(self):
        self.ensure_one()
        return {
            "id": self.id,
            "event_id": self.event_id.id,
            "amount": self.amount,
            "category": self.category,
            "description": self.description or "",
            "document_date": str(self.document_date) if self.document_date else None,
        }
