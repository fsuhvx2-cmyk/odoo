import 'package:shared_preferences/shared_preferences.dart';

import '../api/odoo_client.dart';
import '../utils/default_server_url.dart';

class SessionService {
  Future<Session?> restore() => Session.restore();

  Future<void> clear() => Session.clear();

  Future<void> saveConnection({
    required String baseUrl,
    required String db,
    required String login,
    String? updateBaseUrl,
  }) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('baseUrl', OdooClient.normalizeUrl(baseUrl));
    await p.setString('db', db.trim());
    await p.setString('login', login.trim());
    if (updateBaseUrl != null) {
      final trimmed = updateBaseUrl.trim();
      if (trimmed.isEmpty) {
        await p.remove('updateBaseUrl');
      } else {
        await p.setString('updateBaseUrl', OdooClient.normalizeUrl(trimmed));
      }
    }
  }

  Future<({String baseUrl, String db, String login, String? updateBaseUrl})> readConnection() async {
    final p = await SharedPreferences.getInstance();
    var baseUrl = p.getString('baseUrl') ?? defaultServerUrl();
    baseUrl = normalizeStoredServerUrl(baseUrl);
    if (p.getString('baseUrl') != baseUrl) {
      await p.setString('baseUrl', baseUrl);
    }
    return (
      baseUrl: baseUrl,
      db: p.getString('db') ?? 'odoo',
      login: p.getString('login') ?? 'admin',
      updateBaseUrl: p.getString('updateBaseUrl'),
    );
  }
}
