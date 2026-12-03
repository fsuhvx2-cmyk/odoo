from datetime import date

from odoo import api, fields, models
from odoo.exceptions import UserError, ValidationError

from .vallheim_pipeline import build_pipeline_html


class VallheimEvent(models.Model):
    _name = "vallheim.event"
    _description = "Мероприятие"
    _inherit = ["mail.thread", "mail.activity.mixin"]
    _order = "date_from desc, id desc"

    name = fields.Char(string="Название", required=True, tracking=True)
    code = fields.Char(string="Номер", copy=False, readonly=True, default="/")

    @api.depends("name", "code")
    def _compute_display_name(self):
        for rec in self:
            rec.display_name = rec.event_label()

    def event_label(self):
        """Название и номер, чтобы одинаковые названия не сливались."""
        self.ensure_one()
        name = (self.name or "").strip()
        code = (self.code or "").strip()
        if code and code != "/":
            return f"{name} {code}".strip() if name else code
        return name
    company_id = fields.Many2one(
        "res.company",
        required=True,
        default=lambda self: self.env.company,
        index=True,
    )
    currency_id = fields.Many2one(
        "res.currency",
        string="Валюта",
        default=lambda self: self._vallheim_rub_id(),
        required=True,
    )
    venue_id = fields.Many2one("vallheim.venue", string="Площадка", ondelete="restrict", tracking=True)
    city_id = fields.Many2one(
        "vallheim.city",
        string="Город",
        ondelete="restrict",
        tracking=True,
        index=True,
    )
    title_id = fields.Many2one(
        "vallheim.event.title",
        string="Название (каталог)",
        ondelete="restrict",
        tracking=True,
        index=True,
    )
    warehouse_id = fields.Many2one(
        "stock.warehouse",
        string="Склад отгрузки",
        required=True,
        check_company=True,
        default=lambda self: self.env["stock.warehouse"].search(
            [("company_id", "=", self.env.company.id)], limit=1
        ),
    )
    location_id = fields.Many2one(
        "stock.location",
        string="Локация на площадке",
        check_company=True,
        copy=False,
        help="Внутренняя локация остатков товара на мероприятии.",
    )
    director_id = fields.Many2one(
        "hr.employee",
        string="Директор",
        default=lambda self: self.env.company.vallheim_director_id,
        check_company=True,
    )
    recipient_id = fields.Many2one(
        "hr.employee",
        string="Получатель",
        check_company=True,
        tracking=True,
        help="Один сотрудник, которому выдают товар на это мероприятие.",
    )
    employee_ids = fields.Many2many(
        "hr.employee",
        "vallheim_event_employee_rel",
        "event_id",
        "employee_id",
        string="Сотрудники",
        check_company=True,
        help="Совпадает с получателем. Оставлено для расчёта и старых записей.",
    )
    trade_kind = fields.Selection(
        [("offsite", "Выездная торговля")],
        default="offsite",
        required=True,
        string="Формат",
    )
    date_from = fields.Date(string="С", required=True, tracking=True)
    date_to = fields.Date(string="По", required=True, tracking=True)
    table_count = fields.Integer(
        string="Столов",
        default=1,
        help="Бронь места: 1–3 стола.",
    )
    status = fields.Selection(
        [
            ("draft", "Черновик"),
            ("confirmed", "Подтверждено"),
            ("active", "Идёт"),
            ("closed", "Закрыто"),
        ],
        default="draft",
        required=True,
        tracking=True,
        index=True,
    )
    application_status = fields.Selection(
        [
            ("none", "—"),
            ("idea", "Идея"),
            ("need_register", "Зарегаться"),
            ("application_sent", "Заявка отправлена"),
            ("waiting", "Ждём"),
            ("confirmed", "Подтверждено"),
            ("rejected", "Отказ"),
        ],
        default="none",
        string="Статус заявки",
        tracking=True,
    )
    notes = fields.Text(string="Заметки")

    rent_amount = fields.Monetary(string="Аренда")
    rent_paid_by = fields.Selection(
        [
            ("pending", "Не решено"),
            ("employee", "Сотрудник"),
            ("branch_manager", "Директор филиала"),
            ("free", "Бесплатно"),
        ],
        default="pending",
        string="Кто платит аренду",
    )
    rent_split = fields.Boolean(string="Делить аренду")
    rent_split_mode = fields.Selection(
        [
            ("employees", "Между сотрудниками"),
            ("manager_employee", "Директор и сотрудник"),
        ],
        string="Как делить аренду",
    )
    organizer_id = fields.Many2one("vallheim.organizer", string="Организатор", tracking=True)
    partner_settlement_due = fields.Monetary(string="К расчёту с партнёром")
    partner_settlement_paid = fields.Monetary(string="Выплачено партнёру")
    partner_settlement_status = fields.Selection(
        [
            ("none", "—"),
            ("pending", "Ждём"),
            ("partial", "Частично"),
            ("settled", "Закрыто"),
        ],
        default="none",
        string="Расчёт с партнёром",
    )

    shipment_plan_ids = fields.One2many(
        "vallheim.shipment.plan.line",
        "event_id",
        string="План отгрузки",
    )
    daily_close_ids = fields.One2many("vallheim.daily.close", "event_id", string="Закрытия дня")
    product_close_ids = fields.One2many(
        "vallheim.product.close",
        "event_id",
        string="Закрытие по товарам",
    )
    expense_ids = fields.One2many("vallheim.event.expense", "event_id", string="Расходы")
    settlement_id = fields.One2many("vallheim.settlement", "event_id", string="Расчёт")
    picking_ids = fields.One2many("stock.picking", "vallheim_event_id", string="Складские документы")
    issue_ids = fields.One2many("vallheim.issue", "event_id", string="Документы")
    shipment_posted_at = fields.Datetime(string="Отгрузка проведена", copy=False, readonly=True)

    amount_cash = fields.Monetary(string="Нал")
    amount_card = fields.Monetary(string="Карта")
    amount_transfer = fields.Monetary(string="Перевод")
    goods_share_percent = fields.Float(
        string="Доля ТО к расчёту, %",
        default=60.0,
        help="Как в Excel: к расчёту = ТО × эта доля. По умолчанию 60%.",
    )
    card_fee_percent = fields.Float(
        string="Комиссия терминала, %",
        default=0.0,
        help="Процент эквайринга от суммы карты. Комиссия уходит директору.",
    )

    cash_total = fields.Monetary(string="Касса", compute="_compute_pl")
    turnover = fields.Monetary(
        string="ТО",
        compute="_compute_pl",
        help="Сумма отпуска − сумма товара после мероприятия (розница).",
    )
    goods_issued_amount = fields.Monetary(string="Сумма отпуска", compute="_compute_pl")
    goods_returned_amount = fields.Monetary(string="Сумма после мероприятия", compute="_compute_pl")
    goods_consumed_amount = fields.Monetary(string="ТО (отпуск − после)", compute="_compute_pl")
    markup_plus = fields.Monetary(
        string="Плюс",
        compute="_compute_pl",
        help="Касса − ТО. Наценка на площадке, остаётся сотруднику.",
    )
    settlement_goods = fields.Monetary(
        string="К расчёту",
        compute="_compute_pl",
        help="ТО × доля. Сотрудник отдаёт директору за товар.",
    )
    card_fee_amount = fields.Monetary(
        string="Комиссия терминала",
        compute="_compute_pl",
        help="Карта × % комиссии терминала. Уходит директору.",
    )
    director_due = fields.Monetary(
        string="Итого директору",
        compute="_compute_pl",
        help="К расчёту + аренда (если не платил сотрудник) + комиссия терминала.",
    )
    employee_earn = fields.Monetary(string="Заработок сотрудника", compute="_compute_pl")
    cogs = fields.Monetary(string="Себестоимость", compute="_compute_pl")
    tasting_value = fields.Monetary(
        string="Дегустация (оценка)",
        compute="_compute_pl",
        help="Если касса меньше ТО: ТО − касса. Иначе 0.",
    )
    losses_value = fields.Monetary(string="Потери (себест.)", compute="_compute_pl")
    expenses_total = fields.Monetary(string="Расходы + аренда", compute="_compute_pl")
    profit = fields.Monetary(string="Заработок", compute="_compute_pl")
    return_expected = fields.Boolean(string="Ожидается возврат", compute="_compute_return_expected")
    show_confirm = fields.Boolean(compute="_compute_pipeline")
    show_issue = fields.Boolean(compute="_compute_pipeline")
    show_start = fields.Boolean(compute="_compute_pipeline")
    show_close = fields.Boolean(compute="_compute_pipeline")
    show_return = fields.Boolean(compute="_compute_pipeline")
    show_settlement = fields.Boolean(compute="_compute_pipeline")
    enable_confirm = fields.Boolean(compute="_compute_pipeline")
    enable_issue = fields.Boolean(compute="_compute_pipeline")
    enable_start = fields.Boolean(compute="_compute_pipeline")
    enable_close = fields.Boolean(compute="_compute_pipeline")
    enable_return = fields.Boolean(compute="_compute_pipeline")
    enable_settlement = fields.Boolean(compute="_compute_pipeline")
    pipeline_html = fields.Html(string="Пайплайн", compute="_compute_pipeline", sanitize=False)

    _sql_constraints = [
        (
            "vallheim_event_code_uniq",
            "unique(code, company_id)",
            "Номер мероприятия должен быть уникален в филиале.",
        ),
    ]

    def init(self):
        super().init()
        cr = self.env.cr

        def _table_exists(name: str) -> bool:
            cr.execute(
                """
                SELECT 1
                  FROM information_schema.tables
                 WHERE table_schema = current_schema()
                   AND table_name = %s
                """,
                (name,),
            )
            return bool(cr.fetchone())

        # Fresh install: related tables may not exist yet when this model's init() runs.
        if not _table_exists("vallheim_event"):
            return

        cr.execute(
            """
            UPDATE vallheim_event
               SET trade_kind = 'offsite'
             WHERE trade_kind IS NULL
            """
        )
        missing = self.with_context(active_test=False).search([("code", "in", [False, "/"])])
        for rec in missing:
            rec.code = self.env["ir.sequence"].next_by_code("vallheim.event") or "/"
        if _table_exists("vallheim_event_employee_rel"):
            cr.execute(
                """
                UPDATE vallheim_event e
                   SET recipient_id = sub.employee_id
                  FROM (
                        SELECT DISTINCT ON (event_id) event_id, employee_id
                          FROM vallheim_event_employee_rel
                         ORDER BY event_id, employee_id
                  ) sub
                 WHERE e.recipient_id IS NULL
                   AND e.id = sub.event_id
                """
            )
        cr.execute(
            """
            UPDATE vallheim_event e
               SET currency_id = c.id
              FROM res_currency c
             WHERE c.name = 'RUB'
               AND (e.currency_id IS NULL OR e.currency_id != c.id)
            """
        )
        if _table_exists("vallheim_daily_close"):
            cr.execute(
                """
                UPDATE vallheim_event e
                   SET amount_cash = COALESCE(e.amount_cash, 0) + s.cash,
                       amount_card = COALESCE(e.amount_card, 0) + s.card,
                       amount_transfer = COALESCE(e.amount_transfer, 0) + s.transfer
                  FROM (
                        SELECT event_id,
                               SUM(COALESCE(amount_cash, 0)) AS cash,
                               SUM(COALESCE(amount_card, 0)) AS card,
                               SUM(COALESCE(amount_transfer, 0)) AS transfer
                          FROM vallheim_daily_close
                         GROUP BY event_id
                  ) s
                 WHERE e.id = s.event_id
                   AND COALESCE(e.amount_cash, 0) = 0
                   AND COALESCE(e.amount_card, 0) = 0
                   AND COALESCE(e.amount_transfer, 0) = 0
                   AND (s.cash + s.card + s.transfer) > 0
                """
            )

    @api.model
    def _vallheim_rub_id(self):
        rub = self.env["res.currency"].with_context(active_test=False).search([("name", "=", "RUB")], limit=1)
        return rub.id if rub else self.env.company.currency_id.id

    @api.constrains("date_from", "date_to")
    def _check_dates(self):
        for rec in self:
            if rec.date_from and rec.date_to and rec.date_to < rec.date_from:
                raise ValidationError("Дата окончания не может быть раньше даты начала.")

    @api.constrains("table_count")
    def _check_tables(self):
        for rec in self:
            if rec.table_count < 1 or rec.table_count > 3:
                raise ValidationError("Бронь места: от 1 до 3 столов.")

    @api.constrains("trade_kind")
    def _check_trade_kind(self):
        for rec in self:
            if rec.trade_kind != "offsite":
                raise ValidationError("В модуле только выездная торговля.")

    @api.constrains("goods_share_percent", "card_fee_percent")
    def _check_percents(self):
        for rec in self:
            if rec.goods_share_percent < 0 or rec.goods_share_percent > 100:
                raise ValidationError("Доля ТО к расчёту должна быть от 0 до 100%.")
            if rec.card_fee_percent < 0 or rec.card_fee_percent > 100:
                raise ValidationError("Комиссия терминала должна быть от 0 до 100%.")

    @staticmethod
    def _employee_id_from_commands(commands):
        if not commands:
            return False
        ids = []
        for cmd in commands:
            if not cmd:
                continue
            if cmd[0] == 6:
                ids = list(cmd[2] or [])
            elif cmd[0] in (4, 1):
                ids.append(cmd[1])
        return ids[0] if ids else False

    def _sync_recipient_employees(self):
        for rec in self:
            rec.employee_ids = rec.recipient_id

    @api.onchange("recipient_id")
    def _onchange_recipient_id(self):
        self.employee_ids = self.recipient_id

    @api.onchange("venue_id")
    def _onchange_venue_id(self):
        if self.venue_id and self.venue_id.city_id:
            self.city_id = self.venue_id.city_id

    @api.onchange("title_id")
    def _onchange_title_id(self):
        if self.title_id:
            self.name = self.title_id.name

    @api.model_create_multi
    def create(self, vals_list):
        Title = self.env["vallheim.event.title"]
        for vals in vals_list:
            if not vals.get("code") or vals.get("code") == "/":
                vals["code"] = self.env["ir.sequence"].next_by_code("vallheim.event") or "/"
            title_id = vals.get("title_id")
            title_name = vals.pop("title_name", None)
            if not title_id and title_name:
                title = Title.search_or_create(title_name, vals.get("company_id") or self.env.company.id)
                vals["title_id"] = title.id
            if vals.get("title_id") and not vals.get("name"):
                vals["name"] = Title.browse(vals["title_id"]).name
            if not vals.get("recipient_id"):
                emp_id = self._employee_id_from_commands(vals.get("employee_ids"))
                if emp_id:
                    vals["recipient_id"] = emp_id
            vals.setdefault("trade_kind", "offsite")
        records = super().create(vals_list)
        records._sync_recipient_employees()
        return records

    _SELLER_WRITE_FIELDS = frozenset(
        {
            "amount_cash",
            "amount_card",
            "amount_transfer",
            "notes",
        }
    )
    _CASH_WRITE_FIELDS = frozenset({"amount_cash", "amount_card", "amount_transfer"})

    def _is_recipient_user(self, user=None):
        """Кассу вносит только получатель мероприятия."""
        self.ensure_one()
        user = user or self.env.user
        emp = self.env["hr.employee"].search([("user_id", "=", user.id)], limit=1)
        if not emp or not self.recipient_id:
            return False
        return emp == self.recipient_id

    def cash_edit_blocked_reason(self, user=None):
        """Почему кассу нельзя менять, или False если можно.

        Можно: получатель, после отпуска товара и до закрытия мероприятия.
        Нельзя: до отпуска; после закрытия; после приёмки; после перехода к расчёту.
        """
        self.ensure_one()
        user = user or self.env.user
        goods = self._goods_issue()
        if not goods or goods.state not in self._issue_posted_states():
            return "Кассу можно вносить после отпуска товара."
        if self.status not in ("confirmed", "active"):
            return "Кассу вносят после отпуска и до закрытия мероприятия."
        if not self._is_recipient_user(user):
            return "Кассу вносит только получатель товара."
        if goods.state == "returned":
            return "После приёмки товара кассу менять нельзя."
        Settlement = self.env["vallheim.settlement"]
        if Settlement.search_count([("event_id", "=", self.id)]):
            return "После перехода к расчёту кассу менять нельзя."
        return False

    def assert_can_edit_cash(self, user=None):
        for rec in self:
            reason = rec.cash_edit_blocked_reason(user=user)
            if reason:
                raise UserError(reason)

    def write(self, vals):
        user = self.env.user
        if self._CASH_WRITE_FIELDS & set(vals):
            self.assert_can_edit_cash(user)

        seller_only = user.has_group("vallheim.group_seller") and not (
            user.has_group("vallheim.group_admin")
            or user.has_group("vallheim.group_warehouse")
            or user.has_group("base.group_system")
        )
        if seller_only:
            blocked_seller = []
            for key in vals:
                if key in self._SELLER_WRITE_FIELDS:
                    continue
                field = self._fields.get(key)
                if field is not None and (field.compute or field.related or not field.store):
                    continue
                blocked_seller.append(key)
            if blocked_seller:
                raise UserError(
                    "Продавцу доступно только внесение кассы (нал / карта / перевод) и заметок."
                )

        allowed_when_closed = {
            "amount_cash",
            "amount_card",
            "amount_transfer",
            "notes",
            "partner_settlement_paid",
            "partner_settlement_status",
            "location_id",
            "shipment_posted_at",
        }
        for rec in self:
            if rec.status != "closed":
                continue
            blocked = []
            for key in vals:
                if key in allowed_when_closed:
                    continue
                if key == "status" and vals[key] == "closed":
                    continue
                field = rec._fields.get(key)
                if field is not None and (field.compute or field.related or not field.store):
                    continue
                blocked.append(key)
            if blocked:
                raise UserError("Мероприятие закрыто — редактирование недоступно.")
        res = super().write(vals)
        if "recipient_id" in vals:
            self._sync_recipient_employees()
        return res

    def _is_single_day(self):
        self.ensure_one()
        return self.date_from == self.date_to

    def _assert_editable(self):
        self.ensure_one()
        if self.status == "closed":
            raise UserError("Мероприятие закрыто — редактирование недоступно.")

    def _assert_recipient(self):
        self.ensure_one()
        if not self.recipient_id:
            raise UserError("Укажите одного получателя товара на мероприятие.")

    def action_confirm(self):
        for rec in self:
            rec._assert_editable()
            rec._assert_recipient()
            if rec.status not in ("draft", "confirmed"):
                raise UserError("Подтвердить можно только черновик.")
            rec.status = "confirmed"

    def start_blocked_reason(self):
        """Почему нельзя «Идёт», или False. Для мобилки и кнопок пайплайна."""
        self.ensure_one()
        if self.status == "active":
            return False
        if self.status == "closed":
            return "Мероприятие уже закрыто."
        if self.status != "confirmed":
            return "Сначала подтвердите мероприятие."
        goods = self._goods_issue()
        if not goods:
            return "Сначала начните отпуск товара (склад/директор)."
        if goods.state not in self._issue_posted_states():
            if goods.state == "draft":
                return (
                    "Отпуск ещё в черновике: внесите строки сотрудник+склад и нажмите «Сверить отпуск»."
                )
            return (
                f"Отпуск не проведён на площадку (статус «{goods.state}»). "
                "Сверьте отпуск — товар должен уйти на площадку."
            )
        today = date.today()
        if self.date_from and today < self.date_from:
            return (
                f"Нельзя поставить «Идёт» до даты начала ({self.date_from:%d.%m.%Y})."
            )
        # date_to больше не блокирует старт: иначе после отпуска «опоздавшее»
        # мероприятие зависает навсегда (частый кейс на тестах и выездах).
        return False

    def action_start(self):
        for rec in self:
            rec._assert_editable()
            rec._assert_recipient()
            reason = rec.start_blocked_reason()
            if reason:
                raise UserError(reason)
            rec._ensure_event_location()
            rec.status = "active"
            if rec.date_to and date.today() > rec.date_to:
                rec.message_post(
                    body=(
                        f"Статус «Идёт» поставлен после даты окончания "
                        f"({rec.date_to:%d.%m.%Y}) — догоняющий перевод пайплайна."
                    )
                )

    def action_close(self):
        today = date.today()
        for rec in self:
            if rec.status == "closed":
                raise UserError("Мероприятие уже закрыто.")
            if rec.status != "active":
                raise UserError("Закрыть можно только мероприятие в статусе «Идёт».")
            if today < rec.date_to:
                raise UserError("Мероприятие можно закрыть только после даты окончания.")
            rec.status = "closed"
            rec.message_post(body="Мероприятие закрыто. Ожидается приёмка товара на склад.")

    def action_set_draft(self):
        for rec in self:
            if rec.status == "closed":
                raise UserError("Закрытое мероприятие нельзя перевести в другой статус.")
            rec.status = "draft"

    def _ensure_event_location(self):
        self.ensure_one()
        if self.location_id:
            return self.location_id
        Location = self.env["stock.location"]
        parent = Location.search(
            [
                ("name", "=", "Мероприятия"),
                ("company_id", "=", self.company_id.id),
                ("usage", "=", "view"),
            ],
            limit=1,
        )
        if not parent:
            warehouse = self.warehouse_id
            parent = Location.create(
                {
                    "name": "Мероприятия",
                    "usage": "view",
                    "location_id": warehouse.view_location_id.id,
                    "company_id": self.company_id.id,
                }
            )
        location = Location.create(
            {
                "name": self.code or self.name,
                "usage": "internal",
                "location_id": parent.id,
                "company_id": self.company_id.id,
                "comment": f"Остатки на мероприятии {self.name}",
            }
        )
        self.location_id = location
        return location

    @staticmethod
    def _issue_posted_states():
        return ("done", "return_draft", "return_issued", "return_matched", "returned")

    @staticmethod
    def _issue_returned_states():
        return ("returned",)

    def _goods_issue(self):
        self.ensure_one()
        goods = self.issue_ids.filtered(
            lambda i: i.doc_kind != "return" and i.state != "cancel"
        )
        return goods[:1]

    def _has_return_done(self):
        self.ensure_one()
        goods = self._goods_issue()
        if goods and goods.state in self._issue_returned_states():
            return True
        return bool(
            self.issue_ids.filtered(
                lambda i: i.doc_kind == "return" and i.state in ("done", "returned")
            )
        )

    @api.depends("status", "issue_ids.state", "issue_ids.doc_kind", "settlement_id.status")
    def _compute_pipeline(self):
        posted = self._issue_posted_states()
        for rec in self:
            goods = rec.issue_ids.filtered(
                lambda i: i.doc_kind != "return" and i.state != "cancel"
            )[:1]
            issued_ok = bool(goods) and goods.state in posted
            returned_ok = rec.ids and rec._has_return_done()
            settlement = rec.settlement_id[:1]
            settlement_done = bool(settlement) and settlement.status == "finalized"
            rec.show_confirm = rec.status == "draft"
            rec.show_issue = rec.status == "confirmed" and not issued_ok
            rec.show_start = rec.status == "confirmed" and issued_ok
            rec.show_close = rec.status == "active"
            rec.show_return = rec.status == "closed" and issued_ok and not returned_ok
            rec.show_settlement = (
                rec.status == "closed" and returned_ok and not settlement_done
            )
            rec.enable_confirm = rec.show_confirm
            rec.enable_issue = rec.status != "draft"
            rec.enable_start = rec.show_start
            rec.enable_close = rec.show_close
            rec.enable_return = rec.status == "closed" and issued_ok
            rec.enable_settlement = rec.show_settlement
            if rec.status == "draft":
                current = "confirm"
            elif rec.status == "confirmed" and not issued_ok:
                current = "issue"
            elif rec.status == "confirmed":
                current = "start"
            elif rec.status == "active":
                current = "close"
            elif rec.status == "closed" and not returned_ok:
                current = "return"
            elif rec.status == "closed" and returned_ok and not settlement_done:
                current = "settlement"
            else:
                current = None
            rec.pipeline_html = build_pipeline_html(
                [
                    ("confirm", "Подтвердить"),
                    ("issue", "Начать отпуск"),
                    ("start", "Идёт"),
                    ("close", "Закрыть"),
                    ("return", "Приёмка товара"),
                    ("settlement", "Расчёт"),
                ],
                current,
            )

    def _create_issue_from_plan(self):
        """Черновик выдачи по плану: привязка к мероприятию, без автопроводки склада."""
        self.ensure_one()
        self._assert_recipient()
        Issue = self.env["vallheim.issue"]
        issue = Issue.create(
            {
                "event_id": self.id,
                "doc_kind": "issue",
                "warehouse_id": self.warehouse_id.id,
                "location_src_id": self.warehouse_id.lot_stock_id.id,
                "location_dest_id": self.location_id.id,
                "employee_id": self.recipient_id.id,
            }
        )
        return issue

    def action_create_issue(self):
        self.ensure_one()
        self._assert_recipient()
        self._ensure_event_location()
        issue = self._goods_issue()
        if not issue:
            issue = self.env["vallheim.issue"].create(
                {
                    "event_id": self.id,
                    "doc_kind": "issue",
                    "warehouse_id": self.warehouse_id.id,
                    "location_src_id": self.warehouse_id.lot_stock_id.id,
                    "location_dest_id": self.location_id.id,
                    "employee_id": self.recipient_id.id,
                }
            )
        return {
            "type": "ir.actions.act_window",
            "name": "Выдача и приёмка",
            "res_model": "vallheim.issue",
            "res_id": issue.id,
            "view_mode": "form",
            "target": "current",
        }

    def action_start_issue(self):
        return self.action_create_issue()

    def action_create_return(self):
        self.ensure_one()
        self._assert_recipient()
        if self.status != "closed":
            raise UserError("Приёмка товара — после закрытия мероприятия.")
        issue = self._goods_issue()
        if not issue:
            raise UserError("Нет документа выдачи. Сначала оформите отпуск на площадку.")
        if issue.state == "done":
            issue.action_start_return()
        elif issue.state not in ("return_draft", "return_issued", "return_matched", "returned"):
            raise UserError("Сначала проведите отпуск на площадку.")
        return {
            "type": "ir.actions.act_window",
            "name": "Выдача и приёмка",
            "res_model": "vallheim.issue",
            "res_id": issue.id,
            "view_mode": "form",
            "target": "current",
        }

    def action_mark_shipment_posted(self):
        for rec in self:
            rec.shipment_posted_at = fields.Datetime.now()

    def _product_cost(self, product):
        return product.standard_price or 0.0

    def _docs_value(self, kind):
        self.ensure_one()
        retail = cost = 0.0
        if kind == "issue":
            docs = self.issue_ids.filtered(
                lambda i: i.doc_kind != "return" and i.state in self._issue_posted_states()
            )
            for doc in docs:
                retail += sum(doc.issue_admin_line_ids.mapped("amount"))
                cost += sum(doc.issue_admin_line_ids.mapped("amount_cost"))
        else:
            unified = self.issue_ids.filtered(
                lambda i: i.doc_kind != "return" and i.state == "returned"
            )
            for doc in unified:
                retail += sum(doc.return_admin_line_ids.mapped("amount"))
                cost += sum(doc.return_admin_line_ids.mapped("amount_cost"))
            old = self.issue_ids.filtered(
                lambda i: i.doc_kind == "return" and i.state in ("done", "returned")
            )
            for doc in old:
                lines = doc.return_admin_line_ids or doc.issue_admin_line_ids
                retail += sum(lines.mapped("amount"))
                cost += sum(lines.mapped("amount_cost"))
        return retail, cost

    @api.depends("status", "issue_ids.state", "issue_ids.doc_kind")
    def _compute_return_expected(self):
        for rec in self:
            rec.return_expected = rec.status == "closed" and not rec._has_return_done()

    @api.depends(
        "amount_cash",
        "amount_card",
        "amount_transfer",
        "issue_ids.state",
        "issue_ids.doc_kind",
        "issue_ids.issue_admin_line_ids.qty",
        "issue_ids.issue_admin_line_ids.unit_price",
        "issue_ids.issue_admin_line_ids.cost_price",
        "issue_ids.issue_admin_line_ids.amount",
        "issue_ids.issue_admin_line_ids.amount_cost",
        "issue_ids.return_admin_line_ids.qty",
        "issue_ids.return_admin_line_ids.unit_price",
        "issue_ids.return_admin_line_ids.cost_price",
        "issue_ids.return_admin_line_ids.amount",
        "issue_ids.return_admin_line_ids.amount_cost",
        "expense_ids.amount",
        "rent_amount",
        "rent_paid_by",
        "goods_share_percent",
        "card_fee_percent",
    )
    def _compute_pl(self):
        for rec in self:
            cash = (rec.amount_cash or 0.0) + (rec.amount_card or 0.0) + (rec.amount_transfer or 0.0)
            issued_amount, issued_cost = rec._docs_value("issue")
            returned_amount, returned_cost = rec._docs_value("return")
            turnover = issued_amount - returned_amount
            plus = cash - turnover
            rate = (rec.goods_share_percent or 0.0) / 100.0
            goods_due = turnover * rate
            rent = rec.rent_amount or 0.0
            rent_in_due = rent if rec.rent_paid_by not in ("employee", "free") else 0.0
            card_fee = (rec.amount_card or 0.0) * ((rec.card_fee_percent or 0.0) / 100.0)
            director = goods_due + rent_in_due + card_fee
            employee = cash - director
            expenses = sum(rec.expense_ids.mapped("amount")) + rent
            rec.cash_total = cash
            rec.turnover = turnover
            rec.goods_issued_amount = issued_amount
            rec.goods_returned_amount = returned_amount
            rec.goods_consumed_amount = turnover
            rec.markup_plus = plus
            rec.settlement_goods = goods_due
            rec.card_fee_amount = card_fee
            rec.director_due = director
            rec.employee_earn = employee
            rec.cogs = issued_cost - returned_cost
            rec.tasting_value = -plus if plus < 0 else 0.0
            rec.losses_value = 0.0
            rec.expenses_total = expenses
            rec.profit = employee

    def api_get_pl(self):
        self.ensure_one()
        self._compute_pl()
        return {
            "event_id": self.id,
            "event_name": self.event_label(),
            "revenue": self.cash_total,
            "amount_cash": self.amount_cash or 0.0,
            "amount_card": self.amount_card or 0.0,
            "amount_transfer": self.amount_transfer or 0.0,
            "cash_total": self.cash_total,
            "goods_issued_amount": self.goods_issued_amount,
            "goods_returned_amount": self.goods_returned_amount,
            "goods_consumed_amount": self.goods_consumed_amount,
            "turnover": self.turnover,
            "markup_plus": self.markup_plus,
            "settlement_goods": self.settlement_goods,
            "goods_share_percent": self.goods_share_percent or 0.0,
            "card_fee_percent": self.card_fee_percent or 0.0,
            "card_fee_amount": self.card_fee_amount or 0.0,
            "director_due": self.director_due,
            "employee_earn": self.employee_earn,
            "cogs": self.cogs,
            "tasting_value": self.tasting_value,
            "losses_value": self.losses_value,
            "rent": self.rent_amount or 0.0,
            "rent_paid_by": self.rent_paid_by,
            "expenses": sum(self.expense_ids.mapped("amount")),
            "total_expenses": self.expenses_total,
            "gross_profit": self.cash_total - self.cogs,
            "profit": self.profit,
            "expense_items": [e.api_dump() for e in self.expense_ids],
        }

    def action_open_settlement(self):
        self.ensure_one()
        Settlement = self.env["vallheim.settlement"]
        settlement = Settlement.search([("event_id", "=", self.id)], limit=1)
        if not settlement:
            settlement = Settlement.create(
                {"event_id": self.id, "share_percent": self.goods_share_percent or 60.0}
            )
            settlement._rebuild_lines()
        return {
            "type": "ir.actions.act_window",
            "name": "Расчёт с сотрудниками",
            "res_model": "vallheim.settlement",
            "res_id": settlement.id,
            "view_mode": "form",
            "target": "current",
        }

    def api_dump(self, with_lines=False):
        self.ensure_one()
        data = {
            "id": self.id,
            "code": self.code,
            "name": self.name,
            "label": self.event_label(),
            "status": self.status,
            "application_status": self.application_status,
            "date_from": str(self.date_from) if self.date_from else None,
            "date_to": str(self.date_to) if self.date_to else None,
            "table_count": self.table_count,
            "city_id": self.city_id.id or None,
            "city_name": self.city_id.name if self.city_id else None,
            "title_id": self.title_id.id or None,
            "title_name": self.title_id.name if self.title_id else self.name,
            "venue_id": self.venue_id.id or None,
            "venue_name": self.venue_id.display_name or None,
            "organizer_id": self.organizer_id.id or None,
            "organizer_name": self.organizer_id.name if self.organizer_id else None,
            "warehouse_id": self.warehouse_id.id,
            "location_id": self.location_id.id or None,
            "director_id": self.director_id.id or None,
            "recipient_id": self.recipient_id.id or None,
            "recipient_name": self.recipient_id.name or None,
            "employee_ids": self.employee_ids.ids,
            "employee_names": self.employee_ids.mapped("name"),
            "trade_kind": self.trade_kind,
            "rent_amount": self.rent_amount or 0.0,
            "rent_paid_by": self.rent_paid_by,
            "goods_share_percent": self.goods_share_percent or 0.0,
            "card_fee_percent": self.card_fee_percent or 0.0,
            "notes": self.notes or "",
            "amount_cash": self.amount_cash or 0.0,
            "amount_card": self.amount_card or 0.0,
            "amount_transfer": self.amount_transfer or 0.0,
            "cash_total": self.cash_total,
            "turnover": self.turnover,
            "markup_plus": self.markup_plus,
            "settlement_goods": self.settlement_goods,
            "card_fee_amount": self.card_fee_amount or 0.0,
            "director_due": self.director_due,
            "employee_earn": self.employee_earn,
            "goods_issued_amount": self.goods_issued_amount,
            "goods_returned_amount": self.goods_returned_amount,
            "tasting_value": self.tasting_value,
            "profit": self.profit,
            "return_expected": self.return_expected,
            "can_edit_cash": not bool(self.cash_edit_blocked_reason()),
            "cash_edit_blocked_reason": self.cash_edit_blocked_reason() or None,
            "start_blocked_reason": self.start_blocked_reason() or None,
            "settlement_status": (self.settlement_id[:1].status if self.settlement_id else None),
            "settlement_finalized": bool(
                self.settlement_id[:1] and self.settlement_id[:1].status == "finalized"
            ),
        }
        if with_lines:
            data["shipment_plan"] = [l.api_dump() for l in self.shipment_plan_ids]
            data["documents"] = [i.api_dump() for i in self.issue_ids]
        return data


class VallheimShipmentPlanLine(models.Model):
    _name = "vallheim.shipment.plan.line"
    _description = "План отгрузки на мероприятие"
    _order = "sort_order, id"

    event_id = fields.Many2one("vallheim.event", required=True, ondelete="cascade")
    product_id = fields.Many2one("product.product", required=True, ondelete="restrict")
    quantity = fields.Float(string="Граммы, г", required=True, default=1.0)
    purchase_price = fields.Float(string="Закуп за г, ₽")
    retail_price = fields.Float(string="Розница за г, ₽")
    sort_order = fields.Integer(default=0)
    company_id = fields.Many2one(related="event_id.company_id", store=True)

    _sql_constraints = [
        (
            "vallheim_plan_event_product_uniq",
            "unique(event_id, product_id)",
            "Товар уже есть в плане отгрузки.",
        ),
    ]

    @api.onchange("product_id")
    def _onchange_product(self):
        if self.product_id:
            self.purchase_price = self.product_id.standard_price
            self.retail_price = self.product_id.lst_price

    def api_dump(self):
        self.ensure_one()
        return {
            "id": self.id,
            "product_id": self.product_id.id,
            "product_name": self.product_id.display_name,
            "sku": self.product_id.default_code or "",
            "quantity": self.quantity,
            "purchase_price": self.purchase_price or 0.0,
            "retail_price": self.retail_price or 0.0,
        }
