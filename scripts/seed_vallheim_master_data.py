# Те же профили и номенклатура, что модуль загружает при обновлении.
# Список в vallheim.mobile.api seed_master_data.
#
#   docker exec -i talaria-odoo-1 odoo shell -d odoo --no-http < scripts/seed_vallheim_master_data.py

result = env["vallheim.mobile.api"].sudo().seed_master_data()
env.cr.commit()
print("OK seed", result)
