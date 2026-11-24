import 'package:flutter/material.dart';

import '../../app/app_branding.dart';
import '../../api/odoo_client.dart';
import '../../utils/default_server_url.dart';
import '../../layout/screen_layout.dart';
import '../../services/session_service.dart';
import '../../widgets/common/fade_slide_in.dart';
import 'settings/connection_settings_sheet.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onLoggedIn});
  final void Function(Session) onLoggedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _session = SessionService();
  final password = TextEditingController();
  late TextEditingController url;
  late TextEditingController db;
  late TextEditingController login;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    url = TextEditingController();
    db = TextEditingController();
    login = TextEditingController();
    _prefill();
  }

  Future<void> _prefill() async {
    final saved = await _session.readConnection();
    setState(() {
      url.text = saved.baseUrl;
      db.text = saved.db;
      login.text = saved.login;
    });
  }

  @override
  void dispose() {
    url.dispose();
    db.dispose();
    login.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> _openSettings() async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ConnectionSettingsSheet(
        initialUrl: url.text,
        initialDb: db.text,
        initialLogin: login.text,
      ),
    );
    if (changed == true) {
      final saved = await _session.readConnection();
      setState(() {
        url.text = saved.baseUrl;
        db.text = saved.db;
        login.text = saved.login;
      });
    }
  }

  Future<void> _submit() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await _session.saveConnection(
        baseUrl: url.text,
        db: db.text,
        login: login.text,
      );
      final s = await OdooClient.authenticate(
        baseUrl: url.text,
        db: db.text,
        login: login.text,
        password: password.text,
      );
      if (!mounted) return;
      widget.onLoggedIn(s);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = 'Ошибка входа: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_ethernet_rounded),
            tooltip: 'Сервер',
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              scheme.primaryContainer.withValues(alpha: 0.35),
              scheme.surface,
              scheme.surface,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: AdaptivePage(
              child: FadeSlideIn(
                index: 0,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            AppBranding.name,
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Выезд: отпуск, приёмка, касса',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                        Text(
                          url.text,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: 24),
                        TextField(
                          controller: url,
                          decoration: InputDecoration(
                            labelText: 'Сервер',
                            prefixIcon: const Icon(Icons.dns_outlined),
                            helperText: serverUrlHint(),
                          ),
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: db,
                          decoration: const InputDecoration(
                            labelText: 'База',
                            prefixIcon: Icon(Icons.storage_outlined),
                          ),
                          autocorrect: false,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: login,
                          decoration: const InputDecoration(
                            labelText: 'Логин',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                          autocorrect: false,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: password,
                          decoration: const InputDecoration(
                            labelText: 'Пароль',
                            prefixIcon: Icon(Icons.lock_outline),
                          ),
                          obscureText: true,
                          onSubmitted: (_) => busy ? null : _submit(),
                        ),
                        if (error != null) ...[
                          const SizedBox(height: 12),
                          Text(error!, style: TextStyle(color: scheme.error)),
                        ],
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: busy ? null : _submit,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: busy
                                ? const SizedBox(
                                    key: ValueKey('busy'),
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Text('Войти', key: ValueKey('idle')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
