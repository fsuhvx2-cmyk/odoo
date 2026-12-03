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

  bool get _canEdit => widget.event['can_edit_cash'] == true;

  String? get _blockedReason {
    final r = widget.event['cash_edit_blocked_reason'];
    if (r == null) return null;
    final s = '$r'.trim();
    return s.isEmpty || s == 'null' ? null : s;
  }

  Future<void> _save() async {
    if (!_canEdit) return;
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
    final canEdit = _canEdit;

    return Scaffold(
      appBar: AppBar(title: const Text('Касса мероприятия')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            canEdit
                ? 'ТО за всё мероприятие: наличные, карта и перевод. Вносит получатель.'
                : (_blockedReason ?? 'Кассу сейчас менять нельзя.'),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: cash,
            readOnly: !canEdit,
            decoration: const InputDecoration(
              labelText: 'Наличные, ₽',
              border: OutlineInputBorder(),
            ),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: false,
              signed: false,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: card,
            readOnly: !canEdit,
            decoration: const InputDecoration(
              labelText: 'Безнал / карта, ₽',
              border: OutlineInputBorder(),
            ),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: false,
              signed: false,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: transfer,
            readOnly: !canEdit,
            decoration: const InputDecoration(
              labelText: 'Перевод, ₽',
              border: OutlineInputBorder(),
            ),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: false,
              signed: false,
            ),
          ),
          if (canEdit) ...[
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
        ],
      ),
    );
  }
}
