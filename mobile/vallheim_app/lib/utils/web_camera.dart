import 'package:flutter/foundation.dart';

/// Browser `getUserMedia` / Flutter `camera` on web need a secure context.
/// Works: https://…, http://localhost, http://127.0.0.1
/// Does not work: http://192.168.x.x (LAN) — use HTTPS :8443 for live preview.
///
/// Отдельно: даже на HTTPS live-превью в Flutter web — HtmlElementView.
/// Его нельзя оборачивать в ClipRRect / FittedBox / Opacity, иначе картинка
/// чёрная, а снимок по кнопке всё равно получается.
bool webLiveCameraSupported() {
  if (!kIsWeb) return false;
  final base = Uri.base;
  if (base.isScheme('https')) return true;
  final host = base.host.toLowerCase();
  return host == 'localhost' || host == '127.0.0.1' || host == '[::1]';
}

bool get useLiveCameraPreview {
  if (kIsWeb) return webLiveCameraSupported();
  return defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
}
