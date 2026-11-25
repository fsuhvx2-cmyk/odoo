import 'package:flutter/material.dart';

import 'package:shared_preferences/shared_preferences.dart';

class ConnectionSettingsSheet extends StatefulWidget {
  const ConnectionSettingsSheet({
    super.key,
    required this.initialUrl,
    required this.initialDb,
    required this.initialLogin,
  });

  final String initialUrl;
  final String initialDb;
  final String initialLogin;

  @override
  State<ConnectionSettingsSheet> createState() => _ConnectionSettingsSheetState();
}

class _ConnectionSettingsSheetState extends State<ConnectionSettingsSheet> {
  late final url = TextEditingController(text: widget.initialUrl);
  late final db = TextEditingController(text: widget.initialDb);
  late final login = TextEditingController(text: widget.initialLogin);

  @override
  void dispose() {
    url.dispose();
    db.dispose();
    login.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('baseUrl', url.text.trim());
    await p.setString('db', db.text.trim());
    await p.setString('login', login.text.trim());
    await p.remove('updateBaseUrl');
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Логин', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          TextField(
            controller: login,
            decoration: const InputDecoration(labelText: 'Логин'),
            autocorrect: false,
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('Сохранить')),
        ],
      ),
    );
  }
}
