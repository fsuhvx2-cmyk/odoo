import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';
import '../../models/goods_document.dart';
import '../../process/goods_document_process.dart';
import '../../process/process_screen_mixin.dart';
import '../../utils/formatters.dart';
import '../../widgets/goods/goods_line_wizard_screen.dart';
import '../../widgets/process_pipeline_bar.dart';
import 'goods_document_mixin.dart';

/// Экран директора/склада: только свои строки и сверка.
class GoodsDocumentAdminScreen extends StatefulWidget {
  const GoodsDocumentAdminScreen({
    super.key,
    required this.api,
    required this.issueId,
  });

  final VallheimApi api;
  final int issueId;

  @override
  State<GoodsDocumentAdminScreen> createState() => _GoodsDocumentAdminScreenState();
}

class _GoodsDocumentAdminScreenState extends State<GoodsDocumentAdminScreen>
    with ProcessScreenMixin, GoodsDocumentMixin {
  @override
  VallheimApi get goodsApi => widget.api;

  @override
  int get goodsIssueId => widget.issueId;

  @override
  void initState() {
    super.initState();
    loadDocument();
  }

  ({GoodsDocumentPhase phase, String apiPhase, String title})? _editable(GoodsDocument d) {
    if (d.issue.canEditAdmin) {
      return (phase: d.issue, apiPhase: 'issue', title: 'Отпуск');
    }
    if (d.receive.canEditAdmin) {
      return (phase: d.receive, apiPhase: 'receive', title: 'Приёмка');
    }
    return null;
  }

  Future<void> _matchIssue() => runProcess(() async {
        final raw = await widget.api.issueMatch(widget.issueId);
        setState(() => doc = GoodsDocument.fromJson(raw));
      }, successMessage: 'Отпуск сверен');

  Future<void> _startReceive() => runProcess(() async {
        final raw = await widget.api.receiveStart(widget.issueId);
        setState(() => doc = GoodsDocument.fromJson(raw));
      });

  Future<void> _fillStock() => runProcess(() async {
        final raw = await widget.api.fillReceiveFromStock(widget.issueId);
        setState(() => doc = GoodsDocument.fromJson(raw));
      });

  Future<void> _matchReceive() => runProcess(() async {
        final raw = await widget.api.receiveMatch(widget.issueId);
        setState(() => doc = GoodsDocument.fromJson(raw));
      }, successMessage: 'Приёмка сверена');

  @override
  Widget build(BuildContext context) {
    if (doc == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Отпуск и приёмка')),
        body: Center(child: loading ? const CircularProgressIndicator() : const Text('Нет данных')),
      );
    }

    final d = doc!;
    final editable = _editable(d);

    if (editable != null) {
      return GoodsLineWizardScreen(
        api: widget.api,
        issueId: widget.issueId,
        phase: editable.apiPhase,
        isEmployee: false,
        phaseTitle: editable.title,
        initialLines: [...editable.phase.adminLines],
        pendingPhotos: pendingPhotos,
        embedded: true,
        subtitle: '${d.eventName} · ${d.employeeName}',
        onSaved: () async {
          await loadDocument();
        },
      );
    }

    final process = GoodsDocumentProcess(state: d.state, eventStatus: d.eventStatus);
    final actions = d.actions;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Отпуск и приёмка'),
        actions: [IconButton(onPressed: loadDocument, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(d.name, style: Theme.of(context).textTheme.titleLarge),
          Text('${d.eventName} · ${d.employeeName}'),
          Text(issueStateRu(d.state), style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 12),
          if (d.state != 'cancel') ProcessPipelineBar(plan: process.plan),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (actions.matchIssue)
                FilledButton(onPressed: _matchIssue, child: const Text('Сверить отпуск')),
              if (actions.startReceive)
                FilledButton(onPressed: _startReceive, child: const Text('Начать приёмку')),
              if (actions.fillReceiveStock)
                OutlinedButton(onPressed: _fillStock, child: const Text('Остатки площадки')),
              if (actions.matchReceive)
                FilledButton(onPressed: _matchReceive, child: const Text('Сверить приёмку')),
            ],
          ),
          const SizedBox(height: 16),
          directorPhaseCard(
            title: 'Отпуск',
            phase: d.issue,
            apiPhase: 'issue',
            showMatch: true,
          ),
          directorPhaseCard(
            title: 'Приёмка',
            phase: d.receive,
            apiPhase: 'receive',
            showMatch: d.receive.started,
          ),
          if (!d.receive.started && process.onVenue)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Приёмка станет доступна после закрытия мероприятия.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}
