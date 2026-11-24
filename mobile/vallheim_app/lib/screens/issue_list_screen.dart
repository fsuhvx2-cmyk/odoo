import 'package:flutter/material.dart';

import '../api/odoo_client.dart';
import '../models/app_profile.dart';
import '../utils/formatters.dart';
import '../widgets/common/content_loader.dart';
import '../widgets/common/fade_slide_in.dart';
import '../widgets/common/pressable_card.dart';
import '../widgets/common/status_chip.dart';
import 'goods/goods_document_screen.dart';

enum IssueDocFilter { all, issue, receive }

class IssueListScreen extends StatefulWidget {
  const IssueListScreen({
    super.key,
    required this.api,
    required this.profile,
    this.embedded = false,
  });

  final VallheimApi api;
  final AppProfile profile;
  final bool embedded;

  @override
  State<IssueListScreen> createState() => _IssueListScreenState();
}

class _IssueListScreenState extends State<IssueListScreen> {
  List<Map<String, dynamic>> items = [];
  bool loading = true;
  String? error;
  IssueDocFilter filter = IssueDocFilter.all;

  bool get _mine => widget.profile.isStaff;

  String? get _phase => switch (filter) {
        IssueDocFilter.issue => 'issue',
        IssueDocFilter.receive => 'receive',
        IssueDocFilter.all => null,
      };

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
      final list = await widget.api.issueList(mine: _mine, phase: _phase);
      setState(() => items = list);
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Widget _filterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SegmentedButton<IssueDocFilter>(
        segments: const [
          ButtonSegment(value: IssueDocFilter.all, label: Text('Все')),
          ButtonSegment(value: IssueDocFilter.issue, label: Text('Этап: отпуск')),
          ButtonSegment(value: IssueDocFilter.receive, label: Text('Этап: приёмка')),
        ],
        selected: {filter},
        onSelectionChanged: (s) {
          setState(() => filter = s.first);
          _load();
        },
      ),
    );
  }

  Widget _body() {
    if (loading) {
      return Column(
        children: [
          _filterBar(),
          const Expanded(child: ContentLoader(message: 'Загрузка документов…')),
        ],
      );
    }
    if (error != null) {
      return Column(
        children: [
          _filterBar(),
          Expanded(child: Center(child: Text(error!))),
        ],
      );
    }

    return Column(
      children: [
        _filterBar(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: items.isEmpty
                ? ListView(
                    children: const [
                      SizedBox(height: 120),
                      Center(child: Text('Нет документов')),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: items.length,
                    itemBuilder: (ctx, i) {
                      final doc = items[i];
                      return FadeSlideIn(
                        index: i,
                        child: PressableCard(
                          onTap: () async {
                            await GoodsDocumentScreen.open(
                              ctx,
                              api: widget.api,
                              issueId: doc['id'] as int,
                              profile: widget.profile,
                            );
                            _load();
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${doc['name']}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    StatusChip(
                                      label: '${doc['phase_label'] ?? issueStateRu('${doc['state']}')}',
                                      tone: StatusChipTone.neutral,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text('${doc['event_name']}'),
                                Text('${doc['employee_name']}'),
                                const SizedBox(height: 8),
                                Text(
                                  money.format((doc['amount_total'] as num?)?.toDouble() ?? 0),
                                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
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
        title: Text(widget.profile.issuesMenuTitle),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _body(),
    );
  }
}
