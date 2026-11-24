import 'package:shared_preferences/shared_preferences.dart';

/// Последние введённые наименование и граммы для отпуска/приёмки.
class GoodsEntryPrefs {
  GoodsEntryPrefs._();

  static String _nameKey(String phase, bool employee) =>
      'goods.${employee ? 'emp' : 'admin'}.$phase.last_name';

  static String _qtyKey(String phase, bool employee) =>
      'goods.${employee ? 'emp' : 'admin'}.$phase.last_qty';

  static Future<({String name, String qty})> load({
    required String phase,
    required bool employee,
  }) async {
    final p = await SharedPreferences.getInstance();
    return (
      name: p.getString(_nameKey(phase, employee)) ?? '',
      qty: p.getString(_qtyKey(phase, employee)) ?? '',
    );
  }

  static Future<void> save({
    required String phase,
    required bool employee,
    required String name,
    required String qty,
  }) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_nameKey(phase, employee), name.trim());
    await p.setString(_qtyKey(phase, employee), qty.trim());
  }
}
