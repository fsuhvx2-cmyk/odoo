from odoo import api, fields, models


class VallheimCity(models.Model):
    _name = "vallheim.city"
    _description = "Город (справочник площадок)"
    _order = "name"

    name = fields.Char(required=True)
    is_active = fields.Boolean(default=True)
    company_id = fields.Many2one(
        "res.company",
        required=True,
        default=lambda self: self.env.company,
        index=True,
    )
    venue_ids = fields.One2many("vallheim.venue", "city_id", string="Площадки")
    venue_count = fields.Integer(compute="_compute_venue_count")

    _sql_constraints = [
        (
            "vallheim_city_name_company_uniq",
            "unique(name, company_id)",
            "Город с таким названием уже есть в филиале.",
        ),
    ]

    @api.depends("venue_ids")
    def _compute_venue_count(self):
        for rec in self:
            rec.venue_count = len(rec.venue_ids)

    def api_dump(self):
        self.ensure_one()
        return {
            "id": self.id,
            "name": self.name,
            "is_active": self.is_active,
        }
