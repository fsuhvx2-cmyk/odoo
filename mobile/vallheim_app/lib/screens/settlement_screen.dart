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

  @override
  void initState() {
    super.initState();
    widget.api.settlement(widget.eventId).then((d) {
      setState(() => data = d);
    }).catchError((e) {
      setState(() => error = '$e');
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Расчёт')),
      body: data == null
          ? Center(child: error == null ? const CircularProgressIndicator() : Text(error!))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _row('ТО', money.format((data!['turnover_basis'] as num?)?.toDouble() ?? 0)),
                _row('Касса', money.format((data!['cash_total'] as num?)?.toDouble() ?? 0)),
                _row('Доля', '${data!['share_percent']}%'),
                _row('К расчёту', money.format((data!['goods_due'] as num?)?.toDouble() ?? 0)),
                _row('Директору', money.format((data!['director_due'] as num?)?.toDouble() ?? 0)),
                _row('Заработок', money.format((data!['total_payout'] as num?)?.toDouble() ?? 0)),
                const Divider(),
                ...(data!['lines'] as List).map((raw) {
                  final l = Map<String, dynamic>.from(raw as Map);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${l['employee_name']}'),
                    trailing: Text(money.format((l['payout_amount'] as num?)?.toDouble() ?? 0)),
                  );
                }),
                if (data!['warning'] == 'no_recipient')
                  const Text('Нет получателя на мероприятии.'),
              ],
            ),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [Text(k), Text(v, style: const TextStyle(fontWeight: FontWeight.w600))],
        ),
      );
}
