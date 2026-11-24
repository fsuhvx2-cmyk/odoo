import 'package:flutter/material.dart';

import '../api/odoo_client.dart';
import '../utils/formatters.dart';
import '../widgets/common/content_loader.dart';
import '../widgets/common/status_chip.dart';

class StockReconciliationScreen extends StatefulWidget {
  const StockReconciliationScreen({
    super.key,
    required this.api,
    required this.eventId,
    required this.eventName,
  });

  final VallheimApi api;
  final int eventId;
  final String eventName;

  @override
  State<StockReconciliationScreen> createState() => _StockReconciliationScreenState();
}

class _StockReconciliationScreenState extends State<StockReconciliationScreen> {
  Map<String, dynamic>? data;
  String? error;

  @override
  void initState() {
    super.initState();
    widget.api.stockReconciliation(widget.eventId).then((d) {
      setState(() => data = d);
    }).catchError((e) {
      setState(() => error = '$e');
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Сверка остатков')),
      body: data == null
          ? Center(child: error == null ? const ContentLoader() : Text(error!))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    StatusChip(
                      label: data!['balanced'] == true ? 'Сходится' : 'Есть расхождения',
                      tone: data!['balanced'] == true
                          ? StatusChipTone.success
                          : StatusChipTone.warning,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('ТО ${money.format((data!['turnover'] as num?)?.toDouble() ?? 0)}'),
                const Divider(),
                ...(data!['lines'] as List).map((raw) {
                  final l = Map<String, dynamic>.from(raw as Map);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${l['product_name']}'),
                    subtitle: Text(
                      'отгруз ${grams.format((l['shipped'] as num?)?.toDouble() ?? 0)} · '
                      'вернул ${grams.format((l['returned'] as num?)?.toDouble() ?? 0)} · '
                      'на площадке ${grams.format((l['on_site'] as num?)?.toDouble() ?? 0)}',
                    ),
                    trailing: Icon(
                      l['is_balanced'] == true ? Icons.check_circle : Icons.warning_amber,
                      color: l['is_balanced'] == true
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.error,
                    ),
                  );
                }),
              ],
            ),
    );
  }
}
