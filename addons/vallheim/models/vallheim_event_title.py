from odoo import api, fields, models


class VallheimEventTitle(models.Model):
    _name = "vallheim.event.title"
    _description = "Название мероприятия (повторяемое в разных городах)"
    _order = "name"

    name = fields.Char(string="Название", required=True, index=True)
    company_id = fields.Many2one(
        "res.company",
        required=True,
        default=lambda self: self.env.company,
        index=True,
    )
    event_ids = fields.One2many("vallheim.event", "title_id", string="Выезды")
    event_count = fields.Integer(compute="_compute_stats", string="Выездов")
    city_names = fields.Char(compute="_compute_stats", string="Города")

    _sql_constraints = [
        (
            "vallheim_event_title_name_company_uniq",
            "unique(name, company_id)",
            "Такое название уже есть в филиале.",
        ),
    ]

    @api.depends("event_ids", "event_ids.city_id")
    def _compute_stats(self):
        for rec in self:
            events = rec.event_ids
            rec.event_count = len(events)
            cities = events.mapped("city_id.name")
            rec.city_names = ", ".join(dict.fromkeys(c for c in cities if c))

    def api_dump(self):
        self.ensure_one()
        return {
            "id": self.id,
            "name": self.name,
            "event_count": self.event_count,
            "city_names": self.city_names or "",
        }

    @api.model
    def search_or_create(self, name, company_id=None):
        company_id = company_id or self.env.company.id
        clean = (name or "").strip()
        if not clean:
            raise ValueError("Пустое название")
        title = self.search(
            [("name", "=ilike", clean), ("company_id", "=", company_id)],
            limit=1,
        )
        if not title:
            title = self.create({"name": clean, "company_id": company_id})
        return title

    @api.model
    def migrate_from_events(self):
        Event = self.env["vallheim.event"].sudo()
        cr = self.env.cr
        for event in Event.search([("title_id", "=", False)]):
            if not (event.name or "").strip():
                continue
            title = self.search_or_create(event.name, event.company_id.id)
            city_id = event.city_id.id or (event.venue_id.city_id.id if event.venue_id else None)
            cr.execute(
                """
                UPDATE vallheim_event
                   SET title_id = %s,
                       city_id = COALESCE(city_id, %s)
                 WHERE id = %s
                """,
                (title.id, city_id, event.id),
            )
        cr.flush()
