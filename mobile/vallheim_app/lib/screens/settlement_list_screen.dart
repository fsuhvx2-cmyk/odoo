import 'package:flutter/material.dart';

import '../api/odoo_client.dart';
import '../utils/formatters.dart';
import '../widgets/common/content_loader.dart';
import '../widgets/common/fade_slide_in.dart';
import '../widgets/common/pressable_card.dart';
import 'settlement_screen.dart';

class SettlementListScreen extends StatefulWidget {
  const SettlementListScreen({
    super.key,
    required this.api,
    this.embedded = false,
  });

  final VallheimApi api;
  final bool embedded;

  @override
  State<SettlementListScreen> createState() => _SettlementListScreenState();
}

class _SettlementListScreenState extends State<SettlementListScreen> {
  List<Map<String, dynamic>> items = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final list = await widget.api.settlementList();
      setState(() => items = list);
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Widget _body() {
    if (loading) return const ContentLoader(message: 'Загрузка расчётов…');
    if (error != null) return Center(child: Text(error!));

    return RefreshIndicator(
      onRefresh: _load,
      child: items.isEmpty
          ? ListView(
              children: const [
                SizedBox(height: 120),
                Center(child: Text('Нет расчётов')),
              ],
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: items.length,
              itemBuilder: (ctx, i) {
                final s = items[i];
                return FadeSlideIn(
                  index: i,
                  child: PressableCard(
                    onTap: () {
                      Navigator.push(
                        ctx,
                        MaterialPageRoute(
                          builder: (_) => SettlementScreen(
                            api: widget.api,
                            eventId: s['event_id'] as int,
                          ),
                        ),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${s['event_name']}',
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          Text('Статус: ${s['status']} · ${s['share_percent']}%'),
                          const SizedBox(height: 8),
                          Text(
                            'Выплата ${money.format((s['total_payout'] as num?)?.toDouble() ?? 0)}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _body();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Расчёты'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _body(),
    );
  }
}
