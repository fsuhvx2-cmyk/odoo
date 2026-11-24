from odoo import api, fields, models


class VallheimOrganizer(models.Model):
    _name = "vallheim.organizer"
    _description = "Организатор мероприятий"
    _inherit = ["mail.thread"]
    _order = "name"

    code = fields.Char(string="Номер", copy=False, readonly=True, default="/", index=True)
    name = fields.Char(string="Имя", required=True, tracking=True)
    phone = fields.Char(string="Телефон", index=True)
    company_id = fields.Many2one(
        "res.company",
        required=True,
        default=lambda self: self.env.company,
        index=True,
    )
    telegram = fields.Char(string="Telegram")
    vk = fields.Char(string="VK")
    instagram = fields.Char(string="Instagram")
    website = fields.Char(string="Сайт")
    notes = fields.Text(string="Заметки")
    event_ids = fields.One2many("vallheim.event", "organizer_id", string="Мероприятия")
    event_count = fields.Integer(compute="_compute_event_count", string="Мероприятий")

    _sql_constraints = [
        (
            "vallheim_organizer_name_company_uniq",
            "unique(name, company_id)",
            "Организатор с таким именем уже есть.",
        ),
    ]

    @api.depends("event_ids")
    def _compute_event_count(self):
        for rec in self:
            rec.event_count = len(rec.event_ids)

    @api.model_create_multi
    def create(self, vals_list):
        for vals in vals_list:
            if not vals.get("code") or vals.get("code") == "/":
                vals["code"] = (
                    self.env["ir.sequence"].next_by_code("vallheim.organizer") or "/"
                )
        return super().create(vals_list)

    def api_dump(self, with_events=False):
        self.ensure_one()
        data = {
            "id": self.id,
            "code": self.code,
            "name": self.name,
            "phone": self.phone or "",
            "telegram": self.telegram or "",
            "vk": self.vk or "",
            "instagram": self.instagram or "",
            "website": self.website or "",
            "notes": self.notes or "",
            "event_count": self.event_count,
        }
        if with_events:
            data["events"] = [
                {
                    "id": e.id,
                    "code": e.code,
                    "name": e.name,
                    "city_name": e.city_id.name if e.city_id else "",
                    "date_from": str(e.date_from) if e.date_from else "",
                    "status": e.status,
                }
                for e in self.event_ids[:40]
            ]
        return data
