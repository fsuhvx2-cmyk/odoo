from odoo import api, fields, models


class VallheimVenue(models.Model):
    _name = "vallheim.venue"
    _description = "Площадка (город + ТЦ / рынок)"
    _order = "city_id, name"
    name = fields.Char(string="Название", required=True)
    city_id = fields.Many2one("vallheim.city", string="Город", required=True, ondelete="restrict")
    venue_type = fields.Selection(
        [
            ("tc", "ТЦ"),
            ("market", "Рынок / ярмарка"),
            ("outdoor", "Улица"),
            ("other", "Другое"),
        ],
        default="tc",
        required=True,
        string="Тип",
    )
    notes = fields.Text(string="Заметки")
    is_active = fields.Boolean(default=True)
    company_id = fields.Many2one(
        "res.company",
        related="city_id.company_id",
        store=True,
        index=True,
    )
    event_ids = fields.One2many("vallheim.event", "venue_id", string="Мероприятия")

    _sql_constraints = [
        (
            "vallheim_venue_city_name_uniq",
            "unique(city_id, name)",
            "Площадка с таким названием уже есть в этом городе.",
        ),
    ]

    @api.depends("name", "city_id.name")
    def _compute_display_name(self):
        for rec in self:
            rec.display_name = f"{rec.city_id.name} · {rec.name}" if rec.city_id else (rec.name or "")

    def api_dump(self):
        self.ensure_one()
        return {
            "id": self.id,
            "name": self.name,
            "display_name": self.display_name,
            "city_id": self.city_id.id,
            "city_name": self.city_id.name,
            "venue_type": self.venue_type,
            "notes": self.notes or "",
            "is_active": self.is_active,
        }
