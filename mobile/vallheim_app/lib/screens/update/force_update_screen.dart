import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../api/app_update_api.dart';
import '../../app/app_branding.dart';

class ForceUpdateScreen extends StatefulWidget {
  const ForceUpdateScreen({
    super.key,
    required this.api,
    required this.info,
    required this.localVersionCode,
    required this.localVersionName,
    this.onOpenConnectionSettings,
    this.onSkip,
  });

  final AppUpdateApi api;
  final AppVersionInfo info;
  final int localVersionCode;
  final String localVersionName;
  final VoidCallback? onOpenConnectionSettings;
  final VoidCallback? onSkip;

  @override
  State<ForceUpdateScreen> createState() => _ForceUpdateScreenState();
}

class _ForceUpdateScreenState extends State<ForceUpdateScreen> {
  static const _installChannel = MethodChannel('vallheim/apk_install');

  bool _busy = false;
  String? _error;
  double? _progress;
  File? _downloadedApk;

  Future<bool> _ensureInstallPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      final can = await _installChannel.invokeMethod<bool>('canRequestPackageInstalls');
      if (can == true) return true;
      await _installChannel.invokeMethod<void>('openUnknownSourcesSettings');
      if (!mounted) return false;
      setState(() {
        _error = 'Разрешите установку из этого источника в настройках Android, '
            'затем снова нажмите «Скачать и установить».';
      });
      return false;
    } on PlatformException catch (e) {
      setState(() => _error = 'Не удалось проверить разрешение на установку: ${e.message}');
      return false;
    }
  }

  Future<void> _downloadAndInstall() async {
    if (!Platform.isAndroid) {
      setState(() => _error = 'Автоустановка доступна только на Android.');
      return;
    }
    if (!widget.info.androidAvailable) {
      setState(() => _error = 'Файл обновления пока недоступен на сервере.');
      return;
    }
    final downloadToken = widget.info.downloadToken;
    if (downloadToken == null || downloadToken.isEmpty) {
      setState(() => _error = 'Не удалось получить разрешение на загрузку.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _progress = 0.05;
    });

    try {
      if (!await _ensureInstallPermission()) {
        if (mounted) setState(() => _busy = false);
        return;
      }

      File file;
      final existing = _downloadedApk;
      if (existing != null && await existing.exists() && await existing.length() > 0) {
        file = existing;
        if (mounted) setState(() => _progress = 0.95);
      } else {
        // Внешний каталог приложения — надёжнее для PackageInstaller + FileProvider.
        final dir = await getExternalStorageDirectory() ?? await getTemporaryDirectory();
        file = File('${dir.path}/vallheim-update.apk');

        await widget.api.downloadApkToFile(
          localVersionCode: widget.localVersionCode,
          downloadToken: downloadToken,
          target: file,
          onProgress: (received, total) {
            if (!mounted || total == null || total <= 0) return;
            setState(() => _progress = received / total * 0.9);
          },
        );
        if (!mounted) return;
        setState(() => _progress = 0.95);

        final expectedHash = (widget.info.downloadSha256 ?? '').toLowerCase();
        if (expectedHash.isEmpty) {
          throw Exception('Сервер не передал контрольную сумму обновления.');
        }
        final actualHash = (await sha256.bind(file.openRead()).first).toString();
        if (actualHash != expectedHash) {
          await file.delete().catchError((_) => file);
          throw Exception('Контрольная сумма обновления не совпала.');
        }
        _downloadedApk = file;
      }

      final result = await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );
      if (result.type != ResultType.done) {
        throw Exception(result.message);
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = 1;
        _error = 'Если установщик не открылся — выберите «Установщик пакетов» '
            'и разрешите установку из ${AppBranding.name} в настройках Android.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = null;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canInstall =
        !kIsWeb && Platform.isAndroid && widget.info.androidAvailable;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Icon(Icons.system_update_alt_rounded,
                  size: 64, color: scheme.primary),
              const SizedBox(height: 20),
              Text(
                widget.info.force
                    ? 'Требуется обновление'
                    : 'Доступно обновление',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 12),
              Text(
                'Установлена ${widget.localVersionName} (${widget.localVersionCode}).\n'
                'На сервере ${widget.info.latestVersionName} (${widget.info.latestVersionCode}).'
                '${widget.info.force ? '\nВход без обновления недоступен.' : ''}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 28),
              if (_progress != null) ...[
                LinearProgressIndicator(value: _busy ? _progress : null),
                const SizedBox(height: 16),
              ],
              if (_error != null) ...[
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.error),
                ),
                const SizedBox(height: 16),
              ],
              FilledButton(
                onPressed: _busy || !canInstall ? null : _downloadAndInstall,
                child: Text(
                  _busy
                      ? 'Загрузка…'
                      : (canInstall
                          ? 'Скачать и установить'
                          : 'Обновление недоступно на этой платформе'),
                ),
              ),
              const Spacer(),
              if (widget.onOpenConnectionSettings != null)
                TextButton(
                  onPressed: widget.onOpenConnectionSettings,
                  child: const Text('Настройки подключения'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
