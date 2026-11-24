from odoo import api, fields, models


class IrUiMenu(models.Model):
    _inherit = "ir.ui.menu"

    @api.model
    def _vallheim_hide_purchase_and_invoicing(self):
        """Убрать из меню лишние приложения. Модули остаются."""
        for xid in (
            "purchase.menu_purchase_root",
            "account.menu_finance",
            "mail.menu_root_discuss",
            "base.menu_management",
        ):
            menu = self.env.ref(xid, raise_if_not_found=False)
            if menu:
                menu.active = False


class StockPickingType(models.Model):
    _inherit = "stock.picking.type"

    @api.model
    def _vallheim_disable_outgoing_and_offsite(self):
        """Отключить «Запросы на доставку» и тип «Выездные мероприятия»."""
        outgoing = self.search([("code", "=", "outgoing")])
        outgoing.write({"active": False})
        offsite = self.with_context(active_test=False).search(
            [
                "|",
                ("name", "ilike", "выездн"),
                ("sequence_code", "=", "ВЫЕЗД"),
            ]
        )
        if offsite:
            offsite.write({"active": False})


class StockPicking(models.Model):
    _inherit = "stock.picking"

    vallheim_event_id = fields.Many2one(
        "vallheim.event",
        string="Мероприятие",
        ondelete="set null",
        index=True,
        copy=False,
    )
    vallheim_issue_id = fields.Many2one(
        "vallheim.issue",
        string="Выдача Vallheim",
        ondelete="set null",
        index=True,
        copy=False,
    )
    vallheim_kind = fields.Selection(
        [
            ("shipment_to_event", "Отгрузка на мероприятие"),
            ("return_from_event", "Возврат с мероприятия"),
        ],
        string="Тип для мероприятия",
        copy=False,
        index=True,
    )

    def _action_done(self):
        res = super()._action_done()
        for picking in self:
            if picking.vallheim_kind == "shipment_to_event" and picking.vallheim_event_id:
                if not picking.vallheim_event_id.shipment_posted_at:
                    picking.vallheim_event_id.shipment_posted_at = fields.Datetime.now()
        return res
