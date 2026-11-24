import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../app/app_branding.dart';
import '../api/app_update_api.dart';
import '../api/odoo_client.dart';
import '../screens/login_screen.dart';
import '../screens/settings/connection_settings_sheet.dart';
import '../screens/update/force_update_screen.dart';
import '../screens/update/update_check_blocked_screen.dart';
import '../services/session_service.dart';
import '../shell/main_shell.dart';

class Gate extends StatefulWidget {
  const Gate({super.key});

  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  final _session = SessionService();
  Session? session;
  bool loading = true;

  AppVersionInfo? _requiredUpdate;
  String? _updateCheckError;
  int _localVersionCode = 1;
  String _localVersionName = '0.0.0';
  AppUpdateApi? _updateApi;

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    try {
      if (!kIsWeb) {
        await cleanupStaleUpdateDownloads();
      }
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await _checkRequiredUpdate();
        if (_requiredUpdate != null || _updateCheckError != null) {
          return;
        }
      }
      await _restore();
    } catch (e, st) {
      debugPrint('[Gate] bootstrap failed: $e\n$st');
    } finally {
      if (mounted && loading) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> _checkRequiredUpdate() async {
    var code = 1;
    try {
      final package = await PackageInfo.fromPlatform();
      code = int.tryParse(package.buildNumber) ?? 1;
      _localVersionCode = code;
      _localVersionName = package.version;

      final conn = await _session.readConnection();
      final apiBase = OdooClient.normalizeUrl(conn.updateBaseUrl ?? conn.baseUrl);
      _updateApi = AppUpdateApi(apiBaseUrl: apiBase);
      final info = await _updateApi!
          .fetchVersion(localVersionCode: code)
          .timeout(const Duration(seconds: 8));

      const store = AppUpdatePolicyStore();
      try {
        await store.save(info);
      } catch (e) {
        debugPrint('[AppUpdate] policy cache save failed: $e');
      }

      if (!mounted) return;
      _updateCheckError = null;
      _requiredUpdate = info.requiresUpdate(code) ? info : null;
    } catch (e) {
      debugPrint('[AppUpdate] version check failed: $e');
      CachedUpdatePolicy? cached;
      try {
        cached = await const AppUpdatePolicyStore().load();
      } catch (cacheError) {
        debugPrint('[AppUpdate] policy cache load failed: $cacheError');
      }
      if (!mounted) return;
      if (cached != null && code >= cached.latestVersionCode) {
        _requiredUpdate = null;
        _updateCheckError = null;
        return;
      }
      if (cached != null && code >= cached.minVersionCode) {
        _requiredUpdate = null;
        _updateCheckError =
            'Доступна версия ${cached.latestVersionName} (сборка ${cached.latestVersionCode}). '
            'Подключитесь к серверу Odoo в LAN и нажмите «Повторить».';
        return;
      }
      _requiredUpdate = null;
      _updateCheckError = cached == null
          ? 'Сервер версий недоступен, а подтверждённая минимальная версия '
              'ещё не сохранена. Проверьте URL Odoo и доступность :8069 в LAN.'
          : 'Сервер версий недоступен. Установлена версия $code, '
              'последняя подтверждённая минимальная — ${cached.minVersionCode}.';
    }
  }

  Future<void> _retryUpdateCheck() async {
    if (mounted) {
      setState(() {
        loading = true;
        _updateCheckError = null;
      });
    }
    await _checkRequiredUpdate();
    if (_requiredUpdate == null && _updateCheckError == null) {
      await _restore();
      return;
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _openConnectionSettings() async {
    final conn = await _session.readConnection();
    if (!mounted) return;
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ConnectionSettingsSheet(
        initialUrl: conn.baseUrl,
        initialDb: conn.db,
        initialLogin: conn.login,
      ),
    );
    if (changed == true) {
      await _retryUpdateCheck();
    }
  }

  Future<void> _restore() async {
    final s = await _session.restore();
    if (!mounted) return;
    setState(() {
      session = s;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final updateApi = _updateApi;
    if (_requiredUpdate != null && updateApi != null) {
      final info = _requiredUpdate!;
      return ForceUpdateScreen(
        api: updateApi,
        info: info,
        localVersionCode: _localVersionCode,
        localVersionName: _localVersionName,
        onOpenConnectionSettings: _openConnectionSettings,
        onSkip: info.force
            ? null
            : () async {
                setState(() {
                  _requiredUpdate = null;
                  loading = true;
                });
                await _restore();
              },
      );
    }

    if (_updateCheckError != null) {
      return UpdateCheckBlockedScreen(
        message: _updateCheckError!,
        onRetry: _retryUpdateCheck,
        onOpenConnectionSettings: _openConnectionSettings,
      );
    }

    if (session == null) {
      return LoginScreen(onLoggedIn: (s) => setState(() => session = s));
    }
    return HomeShell(
      session: session!,
      onLogout: () async {
        await _session.clear();
        setState(() => session = null);
      },
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.session, required this.onLogout});

  final Session session;
  final VoidCallback onLogout;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late final VallheimApi api = VallheimApi(OdooClient(widget.session));
  Map<String, dynamic>? boot;
  String? error;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    try {
      final data = await api.bootstrap();
      if (!mounted) return;
      setState(() => boot = data);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = 'Не удалось загрузить профиль: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Scaffold(
        appBar: AppBar(title: Text(AppBranding.name)),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: widget.onLogout,
                child: const Text('Выйти и войти заново'),
              ),
            ],
          ),
        ),
      );
    }
    if (boot == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return MainShell(
      api: api,
      boot: boot!,
      onLogout: widget.onLogout,
    );
  }
}
