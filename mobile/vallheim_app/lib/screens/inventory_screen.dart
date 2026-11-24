import 'package:flutter/material.dart';

import '../api/odoo_client.dart';
import '../utils/formatters.dart';
import '../widgets/common/content_loader.dart';
import '../widgets/common/fade_slide_in.dart';
import '../widgets/common/pressable_card.dart';
import '../widgets/common/status_chip.dart';

enum InventoryTab { receipts, stock }

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({
    super.key,
    required this.api,
    this.embedded = false,
  });

  final VallheimApi api;
  final bool embedded;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  InventoryTab tab = InventoryTab.receipts;
  List<Map<String, dynamic>> pickings = [];
  List<Map<String, dynamic>> stock = [];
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
      if (tab == InventoryTab.receipts) {
        final list = await widget.api.pickingList(pickingCode: 'incoming');
        setState(() => pickings = list);
      } else {
        final list = await widget.api.stockOnHand();
        setState(() => stock = list);
      }
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void _switchTab(InventoryTab next) {
    if (tab == next) return;
    setState(() => tab = next);
    _load();
  }

  Future<void> _openPicking(Map<String, dynamic> row) async {
    final detail = await widget.api.pickingGet(row['id'] as int);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final moves = (detail['moves'] as List?)?.cast<Map>() ?? const [];
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          builder: (_, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            children: [
              Text('${detail['name']}', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 8),
              StatusChip(label: pickingStateRu('${detail['state']}'), tone: StatusChipTone.neutral),
              if (detail['partner_name'] != null) Text('Поставщик: ${detail['partner_name']}'),
              if (detail['origin'] != null && '${detail['origin']}'.isNotEmpty)
                Text('Источник: ${detail['origin']}'),
              if (detail['event_name'] != null) Text('Мероприятие: ${detail['event_name']}'),
              const SizedBox(height: 16),
              Text('Строки', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              ...moves.map((m) {
                final map = Map<String, dynamic>.from(m);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${map['product_name']}'),
                  subtitle: Text(
                    '${grams.format((map['qty_done'] as num?)?.toDouble() ?? 0)} / '
                    '${grams.format((map['qty_demand'] as num?)?.toDouble() ?? 0)} ${map['uom']}',
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }

  Widget _tabBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SegmentedButton<InventoryTab>(
        segments: const [
          ButtonSegment(value: InventoryTab.receipts, label: Text('Поступления')),
          ButtonSegment(value: InventoryTab.stock, label: Text('Остатки')),
        ],
        selected: {tab},
        onSelectionChanged: (s) => _switchTab(s.first),
      ),
    );
  }

  Widget _receiptsList() {
    if (pickings.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 120),
          Center(child: Text('Нет поступлений')),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: pickings.length,
      itemBuilder: (ctx, i) {
        final p = pickings[i];
        return FadeSlideIn(
          index: i,
          child: PressableCard(
            onTap: () => _openPicking(p),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${p['name']}',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      StatusChip(
                        label: pickingStateRu('${p['state']}'),
                        tone: StatusChipTone.neutral,
                      ),
                    ],
                  ),
                  if (p['partner_name'] != null) Text('${p['partner_name']}'),
                  if (p['scheduled_date'] != null) Text('${p['scheduled_date']}'),
                  if (p['event_name'] != null) Text('Мероприятие: ${p['event_name']}'),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _stockList() {
    if (stock.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 120),
          Center(child: Text('Нет остатков')),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: stock.length,
      itemBuilder: (ctx, i) {
        final row = stock[i];
        return FadeSlideIn(
          index: i,
          child: Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text('${row['product_name']}'),
              trailing: Text(
                '${grams.format((row['qty'] as num?)?.toDouble() ?? 0)} ${row['uom']}',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _body() {
    if (loading && pickings.isEmpty && stock.isEmpty) {
      return Column(
        children: [
          _tabBar(),
          const Expanded(child: ContentLoader(message: 'Загрузка склада…')),
        ],
      );
    }
    if (error != null && pickings.isEmpty && stock.isEmpty) {
      return Column(
        children: [
          _tabBar(),
          Expanded(child: Center(child: Text(error!))),
        ],
      );
    }

    return Column(
      children: [
        _tabBar(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: tab == InventoryTab.receipts ? _receiptsList() : _stockList(),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _body();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Склад'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _body(),
    );
  }
}
