from odoo import api, fields, models


class ResCompany(models.Model):
    _inherit = "res.company"

    vallheim_director_id = fields.Many2one(
        "hr.employee",
        string="Директор филиала",
        check_company=True,
    )
    vallheim_region = fields.Char(string="Регион филиала")

    @api.model
    def _vallheim_set_rub_currency(self):
        """Включить рубль в справочнике валют (валюту компании не трогаем — мешает account)."""
        Currency = self.env["res.currency"].with_context(active_test=False)
        rub = Currency.search([("name", "=", "RUB")], limit=1)
        if not rub:
            rub = self.env.ref("base.RUB", raise_if_not_found=False)
        if rub and not rub.active:
            rub.active = True
