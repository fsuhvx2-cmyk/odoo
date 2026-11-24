# Configure Odoo for warehouse + off-site tasting events.
# Run: odoo shell -c ~/.odoorc -d odoo --no-http < thisfile
# or: odoo shell ... then exec(open(...).read())

def setup(env):
    Company = env["res.company"]
    company = Company.browse(1)
    company.write(
        {
            "name": "Vallheim",
        }
    )

    # Russian language
    lang = env["res.lang"].search([("code", "=", "ru_RU")], limit=1)
    if not lang:
        lang = env["res.lang"].with_context(active_test=False).search(
            [("code", "=", "ru_RU")], limit=1
        )
    if lang:
        if not lang.active:
            lang.active = True
        admin = env.ref("base.user_admin")
        admin.write({"lang": "ru_RU"})
        company.partner_id.write({"lang": "ru_RU"})

    Warehouse = env["stock.warehouse"]
    wh = Warehouse.search([("company_id", "=", company.id)], limit=1)
    if not wh:
        wh = Warehouse.create(
            {
                "name": "Основной склад",
                "code": "СКЛ",
                "company_id": company.id,
            }
        )
    else:
        wh.write({"name": "Основной склад", "code": wh.code or "СКЛ"})

    # Отключить доставки (outgoing) и старый тип «Выездные»
    PickingType = env["stock.picking.type"]
    PickingType._vallheim_disable_outgoing_and_offsite()

    Category = env["product.category"]
    cat = Category.search([("name", "=", "Выездные / дегустация")], limit=1)
    if not cat:
        cat = Category.create(
            {
                "name": "Выездные / дегустация",
                "property_cost_method": "average",
                "property_valuation": "real_time",
            }
        )

    Product = env["product.product"]
    samples = [
        ("DEG-WINE-01", "Образец для дегустации (вино)", "unit"),
        ("DEG-SNACK-01", "Закуска к дегустации", "unit"),
        ("EVENT-KIT-01", "Набор для выездного мероприятия", "unit"),
    ]
    created = []
    for default_code, name, _uom in samples:
        p = Product.search([("default_code", "=", default_code)], limit=1)
        if not p:
            p = Product.create(
                {
                    "name": name,
                    "default_code": default_code,
                    "type": "consu",
                    "is_storable": True,
                    "categ_id": cat.id,
                    "list_price": 0.0,
                    "standard_price": 100.0,
                    "tracking": "none",
                }
            )
        created.append(p.display_name)

    # Ensure inventory app menu language / company currency RUB if available
    rub = env["res.currency"].search([("name", "=", "RUB")], limit=1)
    if rub:
        if not rub.active:
            rub.active = True
        company.currency_id = rub.id

    env.cr.commit()
    return {
        "company": company.name,
        "warehouse": wh.name,
        "category": cat.display_name,
        "products": created,
        "admin_lang": admin.lang if lang else None,
        "outgoing_disabled": True,
    }


print(setup(env))
