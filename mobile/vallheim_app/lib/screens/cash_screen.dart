import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';

class CashScreen extends StatefulWidget {
  const CashScreen({super.key, required this.api, required this.event});

  final VallheimApi api;
  final Map<String, dynamic> event;

  @override
  State<CashScreen> createState() => _CashScreenState();
}

class _CashScreenState extends State<CashScreen> {
  late final cash = TextEditingController(text: _n(widget.event['amount_cash']));
  late final card = TextEditingController(text: _n(widget.event['amount_card']));
  late final transfer = TextEditingController(text: _n(widget.event['amount_transfer']));
  bool busy = false;

  String _n(dynamic v) => ((v as num?)?.toDouble() ?? 0).toStringAsFixed(0);

  @override
  void dispose() {
    cash.dispose();
    card.dispose();
    transfer.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      await widget.api.setCash(
        eventId: widget.event['id'] as int,
        cash: double.tryParse(cash.text.replaceAll(',', '.')) ?? 0,
        card: double.tryParse(card.text.replaceAll(',', '.')) ?? 0,
        transfer: double.tryParse(transfer.text.replaceAll(',', '.')) ?? 0,
      );
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Касса мероприятия')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'ТО за всё мероприятие: наличные, карта и перевод.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: cash,
            decoration: const InputDecoration(
              labelText: 'Наличные, ₽',
              border: OutlineInputBorder(),
            ),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: card,
            decoration: const InputDecoration(
              labelText: 'Безнал / карта, ₽',
              border: OutlineInputBorder(),
            ),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: transfer,
            decoration: const InputDecoration(
              labelText: 'Перевод, ₽',
              border: OutlineInputBorder(),
            ),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 28),
          FilledButton(
            onPressed: busy ? null : _save,
            child: busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Сохранить'),
          ),
        ],
      ),
    );
  }
}
