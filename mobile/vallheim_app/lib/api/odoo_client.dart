import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiException implements Exception {
  ApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class Session {
  Session({
    required this.baseUrl,
    required this.db,
    required this.login,
    required this.password,
    required this.uid,
  });

  final String baseUrl;
  final String db;
  final String login;
  final String password;
  final int uid;

  // LAN HTTP: SharedPreferences only (secure storage needs HTTPS / secure context).
  static const _passwordKey = 'password';

  static Future<Session?> restore() async {
    final p = await SharedPreferences.getInstance();
    final uid = p.getInt('uid');
    final baseUrl = p.getString('baseUrl');
    final db = p.getString('db');
    final login = p.getString('login');
    final password = p.getString(_passwordKey);
    if (uid == null ||
        baseUrl == null ||
        db == null ||
        login == null ||
        password == null ||
        password.isEmpty) {
      return null;
    }
    return Session(
      baseUrl: baseUrl,
      db: db,
      login: login,
      password: password,
      uid: uid,
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('baseUrl', baseUrl);
    await p.setString('db', db);
    await p.setString('login', login);
    await p.setString(_passwordKey, password);
    await p.setInt('uid', uid);
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('uid');
    await p.remove(_passwordKey);
  }
}

class OdooClient {
  OdooClient(this.session);

  final Session session;

  static String normalizeUrl(String raw) {
    var url = raw.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    // Page is /app/ — if user pasted that path, JSON-RPC would hit /app/jsonrpc (405).
    if (url.endsWith('/app')) {
      url = url.substring(0, url.length - 4);
    }
    return url;
  }

  static Future<Session> authenticate({
    required String baseUrl,
    required String db,
    required String login,
    required String password,
  }) async {
    final url = normalizeUrl(baseUrl);
    final uid = await _rpc(
      url,
      service: 'common',
      method: 'authenticate',
      args: [db, login, password, {}],
    );
    final uidInt = uid is int
        ? uid
        : (uid is num ? uid.toInt() : int.tryParse('$uid'));
    if (uidInt == null || uidInt <= 0) {
      throw ApiException('Неверный логин или пароль.');
    }
    final session = Session(
      baseUrl: url,
      db: db.trim(),
      login: login.trim(),
      password: password,
      uid: uidInt,
    );
    // Do not block login if prefs fail (common on locked-down tablet browsers).
    try {
      await session.save();
    } catch (_) {}
    return session;
  }

  Future<dynamic> call(
    String method, [
    List<dynamic> args = const [],
    Map<String, dynamic> kwargs = const {},
  ]) {
    return _rpc(
      session.baseUrl,
      service: 'object',
      method: 'execute_kw',
      args: [
        session.db,
        session.uid,
        session.password,
        'vallheim.mobile.api',
        method,
        args,
        kwargs,
      ],
    );
  }

  static Future<dynamic> _rpc(
    String baseUrl, {
    required String service,
    required String method,
    required List<dynamic> args,
  }) async {
    final uri = Uri.parse('$baseUrl/jsonrpc');
    final payload = {
      'jsonrpc': '2.0',
      'method': 'call',
      'params': {
        'service': service,
        'method': method,
        'args': args,
      },
      'id': 1,
    };
    http.Response response;
    try {
      response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('Connection refused') ||
          msg.contains('Failed host lookup') ||
          msg.contains('Network is unreachable') ||
          msg.contains('Connection timed out')) {
        throw ApiException(
          'Сервер недоступен по адресу $baseUrl. '
          'На Linux/desktop: http://127.0.0.1:8069',
        );
      }
      throw ApiException('Нет связи с сервером: $e');
    }
    if (response.statusCode >= 400) {
      throw ApiException('HTTP ${response.statusCode}');
    }
    final body = jsonDecode(response.body);
    if (body is Map && body['error'] != null) {
      final err = body['error'] as Map;
      final data = err['data'];
      final msg = data is Map
          ? (data['message'] ?? data['name'] ?? err['message'])
          : err['message'];
      throw ApiException('$msg');
    }
    return body['result'];
  }
}

class VallheimApi {
  VallheimApi(this.client);
  final OdooClient client;

  /// LRU превью фото (не растёт бесконечно за сессию).
  static const int _photoCacheMax = 24;
  final LinkedHashMap<int, Uint8List> _photoCache = LinkedHashMap();

  Future<Map<String, dynamic>> bootstrap() async =>
      Map<String, dynamic>.from(await client.call('bootstrap'));

  Future<Map<String, dynamic>> dashboard() async =>
      Map<String, dynamic>.from(await client.call('dashboard'));

  Future<List<Map<String, dynamic>>> eventList({bool mine = false, List<String>? statuses}) async {
    final raw = await client.call('event_list', [
      statuses,
      mine,
    ]);
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> issueList({bool mine = false, String? phase}) async {
    final raw = await client.call('issue_list', [mine, phase]);
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> settlementList() async {
    final raw = await client.call('settlement_list');
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> eventGet(int id) async =>
      Map<String, dynamic>.from(await client.call('event_get', [id]));

  Future<Map<String, dynamic>> eventConfirm(int id) async =>
      Map<String, dynamic>.from(await client.call('event_confirm', [id]));

  Future<Map<String, dynamic>> eventStart(int id) async =>
      Map<String, dynamic>.from(await client.call('event_start', [id]));

  Future<Map<String, dynamic>> eventClose(int id) async =>
      Map<String, dynamic>.from(await client.call('event_close', [id]));

  Future<Map<String, dynamic>> eventStartReturn(int id) async =>
      Map<String, dynamic>.from(await client.call('event_start_return', [id]));

  Future<Map<String, dynamic>> setCash({
    required int eventId,
    required double cash,
    required double card,
    required double transfer,
  }) async =>
      Map<String, dynamic>.from(await client.call('event_set_turnover', [
        eventId,
        cash,
        card,
        transfer,
      ]));

  Future<Map<String, dynamic>> settlement(int eventId) async =>
      Map<String, dynamic>.from(await client.call('settlement_preview', [eventId]));

  Future<Map<String, dynamic>> settlementFinalize(int eventId) async =>
      Map<String, dynamic>.from(
        await client.call('settlement_finalize', [eventId]),
      );

  Future<List<Map<String, dynamic>>> productSearch(String q) async {
    final raw = await client.call('product_search', [q]);
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> productCatalog({int limit = 5000}) async {
    final raw = await client.call('product_catalog', [limit]);
    final map = Map<String, dynamic>.from(raw as Map);
    final items = map['items'];
    if (items is! List) return [];
    return items.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> issueStart(int eventId) async =>
      Map<String, dynamic>.from(await client.call('issue_start', [eventId]));

  Future<Map<String, dynamic>> issueGet(int issueId) async =>
      Map<String, dynamic>.from(await client.call('issue_get', [issueId]));

  Future<Map<String, dynamic>> saveEmp({
    required int issueId,
    required String phase,
    required List<Map<String, dynamic>> lines,
  }) async {
    // Не чистим весь кэш: live-таблица другой стороны держит превью по id.
    // Инвалидация — точечно через invalidateLinePhoto / write_date.
    return Map<String, dynamic>.from(
      await client.call('issue_save_emp_lines', [issueId, phase, lines]),
    );
  }

  void invalidateLinePhoto(int lineId) {
    _photoCache.remove(lineId);
  }

  void putLinePhoto(int lineId, Uint8List bytes) {
    _photoCache.remove(lineId);
    _photoCache[lineId] = bytes;
    _trimPhotoCache();
  }

  void clearPhotoCache() => _photoCache.clear();

  void _trimPhotoCache() {
    while (_photoCache.length > _photoCacheMax) {
      _photoCache.remove(_photoCache.keys.first);
    }
  }

  Future<Map<String, dynamic>> saveAdmin({
    required int issueId,
    required String phase,
    required List<Map<String, dynamic>> lines,
  }) async =>
      Map<String, dynamic>.from(
        await client.call('issue_save_admin_lines', [issueId, phase, lines]),
      );

  Future<Map<String, dynamic>> issueMatch(int issueId) async =>
      Map<String, dynamic>.from(await client.call('issue_match', [issueId]));

  Future<Map<String, dynamic>> receiveStart(int issueId) async =>
      Map<String, dynamic>.from(await client.call('receive_start', [issueId]));

  Future<Map<String, dynamic>> receiveMatch(int issueId) async =>
      Map<String, dynamic>.from(await client.call('receive_match', [issueId]));

  Future<Map<String, dynamic>> fillReceiveFromStock(int issueId) async =>
      Map<String, dynamic>.from(await client.call('issue_fill_from_stock', [issueId]));

  Future<Map<String, dynamic>> stockReconciliation(int eventId) async =>
      Map<String, dynamic>.from(await client.call('stock_reconciliation', [eventId]));

  Future<List<Map<String, dynamic>>> employeeList({String? search, int limit = 80}) async {
    final raw = await client.call('employee_list', [search, limit]);
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> employeeGet(int id) async =>
      Map<String, dynamic>.from(await client.call('employee_get', [id]));

  Future<List<Map<String, dynamic>>> pickingList({
    String? pickingCode,
    String? state,
    int limit = 80,
  }) async {
    final raw = await client.call('picking_list', [pickingCode, state, limit]);
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> pickingGet(int id) async =>
      Map<String, dynamic>.from(await client.call('picking_get', [id]));

  Future<List<Map<String, dynamic>>> stockOnHand({String? search, int limit = 120}) async {
    final raw = await client.call('stock_on_hand', [search, limit]);
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> venueList({
    int? cityId,
    String? search,
    int limit = 80,
  }) async {
    // search via kwargs — avoids "takes N positional args" if server/client drift
    final raw = await client.call(
      'venue_list',
      [cityId, limit],
      {if (search != null && search.isNotEmpty) 'search': search},
    );
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> cityList({String? search, int limit = 80}) async {
    final raw = await client.call(
      'city_list',
      [limit],
      {if (search != null && search.isNotEmpty) 'search': search},
    );
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> cityCreate(Map<String, dynamic> values) async =>
      Map<String, dynamic>.from(await client.call('city_create', [values]));

  Future<Map<String, dynamic>> venueCreate(Map<String, dynamic> values) async =>
      Map<String, dynamic>.from(await client.call('venue_create', [values]));

  Future<List<Map<String, dynamic>>> eventTitleSearch({String? search, int limit = 40}) async {
    final raw = await client.call('event_title_search', [search, limit]);
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> organizerList({String? search, int limit = 80}) async {
    final raw = await client.call('organizer_list', [search, limit]);
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> organizerGet(int id) async =>
      Map<String, dynamic>.from(await client.call('organizer_get', [id]));

  Future<Map<String, dynamic>> organizerCreate(Map<String, dynamic> values) async =>
      Map<String, dynamic>.from(await client.call('organizer_create', [values]));

  Future<Map<String, dynamic>> eventCreate(Map<String, dynamic> values) async =>
      Map<String, dynamic>.from(await client.call('event_create', [values]));

  Future<List<Map<String, dynamic>>> adminProductList({String? search, int limit = 200}) async {
    final raw = await client.call('admin_product_list', [], {
      if (search != null && search.isNotEmpty) 'search': search,
      'limit': limit,
    });
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> adminProductCreate({
    required String name,
    required num price,
  }) async =>
      Map<String, dynamic>.from(
        await client.call('admin_product_create', [
          {'name': name, 'price': price},
        ]),
      );

  Future<List<Map<String, dynamic>>> adminProfileList({String? search, int limit = 80}) async {
    final raw = await client.call('admin_profile_list', [], {
      if (search != null && search.isNotEmpty) 'search': search,
      'limit': limit,
    });
    return (raw as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> adminProfileCreate({
    required String name,
    required String login,
    required String password,
    required String role,
  }) async =>
      Map<String, dynamic>.from(
        await client.call('admin_profile_create', [
          {
            'name': name,
            'login': login,
            'password': password,
            'role': role,
          },
        ]),
      );

  Future<Uint8List?> issueLinePhoto(int lineId, {bool force = false}) async {
    if (!force && _photoCache.containsKey(lineId)) {
      // LRU touch.
      final hit = _photoCache.remove(lineId)!;
      _photoCache[lineId] = hit;
      return hit;
    }
    final raw = await client.call('issue_line_photo', [lineId]);
    final map = Map<String, dynamic>.from(raw as Map);
    final b64 = map['photo']?.toString();
    if (b64 == null || b64.isEmpty) {
      _photoCache.remove(lineId);
      return null;
    }
    final bytes = base64Decode(b64);
    putLinePhoto(lineId, bytes);
    return bytes;
  }
}
