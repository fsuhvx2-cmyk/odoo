import 'package:flutter/foundation.dart';

/// URL Odoo по умолчанию для текущей платформы.
String defaultServerUrl() {
  if (kIsWeb) {
    final uri = Uri.base;
    if (uri.hasScheme && uri.host.isNotEmpty) {
      // Same origin as the SPA: http://…:8069 or https://…:8443 (live camera).
      return uri.origin;
    }
    return 'http://127.0.0.1:8069';
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:8069';
  }
  return 'http://127.0.0.1:8069';
}

String serverUrlHint() {
  if (kIsWeb) {
    return 'Тот же хост, что в адресной строке (для камеры — https://…:8443)';
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return 'Эмулятор: http://10.0.2.2:8069 · планшет: http://<IP-ПК>:8069';
  }
  return 'ПК: http://127.0.0.1:8069 · планшет: http://<IP-ПК>:8069';
}

/// Нормализация сохранённого URL (эмулятор, старый порт 8000).
String normalizeStoredServerUrl(String url) {
  var normalized = url;
  if (normalized.contains(':8000')) {
    normalized = normalized.replaceFirst(':8000', ':8069');
  }
  // Web: always use the page origin so HTTPS :8443 keeps API + getUserMedia in sync.
  if (kIsWeb) {
    final page = Uri.base;
    if (page.hasScheme && page.host.isNotEmpty) {
      return page.origin;
    }
    return normalized;
  }
  final desktop = defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.windows;
  if (desktop && normalized.contains('10.0.2.2')) {
    return 'http://127.0.0.1:8069';
  }
  return normalized;
}
