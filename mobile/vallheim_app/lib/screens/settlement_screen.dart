import 'package:flutter/material.dart';

import '../api/odoo_client.dart';
import '../utils/formatters.dart';

class SettlementScreen extends StatefulWidget {
  const SettlementScreen({super.key, required this.api, required this.eventId});

  final VallheimApi api;
  final int eventId;

  @override
  State<SettlementScreen> createState() => _SettlementScreenState();
}

class _SettlementScreenState extends State<SettlementScreen> {
  Map<String, dynamic>? data;
  String? error;
  bool busy = false;

  bool get _finalized => '${data?['status']}' == 'finalized';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await widget.api.settlement(widget.eventId);
      if (!mounted) return;
      setState(() {
        data = d;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => error = '$e');
    }
  }

  Future<void> _finalize() async {
    if (busy || _finalized) return;
    setState(() => busy = true);
    try {
      final d = await widget.api.settlementFinalize(widget.eventId);
      if (!mounted) return;
      setState(() => data = d);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Расчёт зафиксирован')),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось зафиксировать: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_finalized ? 'Расчёт ✓' : 'Расчёт'),
      ),
      body: data == null
          ? Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : Text(error!),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_finalized)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Расчёт зафиксирован. Только просмотр.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Colors.green.shade800,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                _row(
                  'ТО',
                  money.format(
                    (data!['turnover_basis'] as num?)?.toDouble() ?? 0,
                  ),
                ),
                _row(
                  'Касса',
                  money.format(
                    (data!['cash_total'] as num?)?.toDouble() ?? 0,
                  ),
                ),
                _row('Доля', '${data!['share_percent']}%'),
                _row(
                  'К расчёту',
                  money.format(
                    (data!['goods_due'] as num?)?.toDouble() ?? 0,
                  ),
                ),
                if (((data!['rent_in_due'] as num?)?.toDouble() ?? 0) != 0)
                  _row(
                    'Аренда',
                    money.format(
                      (data!['rent_in_due'] as num?)?.toDouble() ?? 0,
                    ),
                  ),
                if (((data!['card_fee_in_due'] as num?)?.toDouble() ?? 0) != 0)
                  _row(
                    'Комиссия терминала${data!['card_fee_percent'] != null ? ' (${data!['card_fee_percent']}%)' : ''}',
                    money.format(
                      (data!['card_fee_in_due'] as num?)?.toDouble() ?? 0,
                    ),
                  ),
                _row(
                  'Директору',
                  money.format(
                    (data!['director_due'] as num?)?.toDouble() ?? 0,
                  ),
                ),
                _row(
                  'Заработок',
                  money.format(
                    (data!['total_payout'] as num?)?.toDouble() ?? 0,
                  ),
                ),
                const Divider(),
                ...(data!['lines'] as List).map((raw) {
                  final l = Map<String, dynamic>.from(raw as Map);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${l['employee_name']}'),
                    trailing: Text(
                      money.format(
                        (l['payout_amount'] as num?)?.toDouble() ?? 0,
                      ),
                    ),
                  );
                }),
                if (data!['warning'] == 'no_recipient')
                  Text(
                    'Нет получателя на мероприятии.',
                    style: TextStyle(color: scheme.error),
                  ),
                if (!_finalized) ...[
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: busy || data!['warning'] == 'no_recipient'
                        ? null
                        : _finalize,
                    child: busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Зафиксировать расчёт'),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k),
            Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      );
}
