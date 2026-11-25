import 'package:flutter/material.dart';

import '../models/app_profile.dart';
import '../services/session_service.dart';
import 'settings/connection_settings_sheet.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.profile,
    required this.onLogout,
    this.embedded = false,
  });

  final AppProfile profile;
  final VoidCallback onLogout;
  final bool embedded;

  Future<void> _openConnection(BuildContext context) async {
    final session = SessionService();
    final conn = await session.readConnection();
    if (!context.mounted) return;
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ConnectionSettingsSheet(
        initialUrl: conn.baseUrl,
        initialDb: conn.db,
        initialLogin: conn.login,
      ),
    );
  }

  Widget _body(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: Text('${profile.user['name']}'),
          subtitle: Text('${profile.personaLabel} · ${profile.company['name']}'),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.settings_ethernet_rounded),
          title: const Text('Логин'),
          subtitle: Text(profile.user['login']?.toString() ?? 'Сменить логин'),
          onTap: () => _openConnection(context),
        ),
        ListTile(
          leading: Icon(Icons.logout, color: Theme.of(context).colorScheme.error),
          title: Text('Выйти', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          onTap: onLogout,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (embedded) return _body(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: _body(context),
    );
  }
}
