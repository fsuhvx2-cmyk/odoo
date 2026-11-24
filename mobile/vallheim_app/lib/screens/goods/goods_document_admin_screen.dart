import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';
import '../../models/goods_document.dart';
import '../../process/goods_document_process.dart';
import '../../process/process_screen_mixin.dart';
import '../../utils/formatters.dart';
import '../../widgets/goods/goods_line_wizard_screen.dart';
import '../../widgets/goods/goods_phase_review_screen.dart';
import '../../widgets/process_pipeline_bar.dart';
import 'goods_document_mixin.dart';

enum _PhaseMode { hub, wizard, review }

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
  String? _phase;
  _PhaseMode _mode = _PhaseMode.hub;

  @override
  VallheimApi get goodsApi => widget.api;

  @override
  int get goodsIssueId => widget.issueId;

  @override
  void initState() {
    super.initState();
    loadDocument().then((_) => _applyInitialView());
  }

  void _applyInitialView() {
    if (!mounted || doc == null) return;
    final d = doc!;
    if (d.issue.canEditAdmin || d.state == 'draft') {
      _openPhase('issue');
      return;
    }
    if (d.receive.canEditAdmin || d.receive.started) {
      _openPhase('receive');
    }
  }

  ({String apiPhase, String title, GoodsDocumentPhase phase, String matchLabel})? _readyToMatch(
    GoodsDocument d,
  ) {
    if (d.actions.matchIssue &&
        d.issue.empLines.isNotEmpty &&
        d.issue.adminLines.isNotEmpty) {
      return (
        apiPhase: 'issue',
        title: 'Отпуск',
        phase: d.issue,
        matchLabel: 'Сверить отпуск',
      );
    }
    if (d.actions.matchReceive &&
        d.receive.empLines.isNotEmpty &&
        d.receive.adminLines.isNotEmpty) {
      return (
        apiPhase: 'receive',
        title: 'Приёмка',
        phase: d.receive,
        matchLabel: 'Сверить приёмку',
      );
    }
    return null;
  }

  GoodsDocumentPhase _phaseData(GoodsDocument d, String apiPhase) {
    return apiPhase == 'receive' ? d.receive : d.issue;
  }

  String _phaseTitle(String apiPhase) => apiPhase == 'receive' ? 'Приёмка' : 'Отпуск';

  void _backToHub() {
    setState(() {
      _phase = null;
      _mode = _PhaseMode.hub;
    });
  }

  void _openPhase(String apiPhase) {
    final d = doc!;
    final phase = _phaseData(d, apiPhase);
    final hasOwn = phase.adminLines.isNotEmpty;
    final canEdit = phase.canEditAdmin;

    if (apiPhase == 'receive' && !phase.started && !hasOwn && !canEdit) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Приёмка — после закрытия мероприятия')),
      );
      return;
    }

    if (canEdit && !hasOwn && !phase.matchOk) {
      setState(() {
        _phase = apiPhase;
        _mode = _PhaseMode.wizard;
      });
      return;
    }

    if (hasOwn || phase.matchOk || phase.empLines.isNotEmpty) {
      setState(() {
        _phase = apiPhase;
        _mode = _PhaseMode.review;
      });
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${_phaseTitle(apiPhase)}: данных пока нет')),
    );
  }

  Future<void> _matchIssue() => runProcess(() async {
        final raw = await widget.api.issueMatch(widget.issueId);
        final updated = GoodsDocument.fromJson(raw);
        setState(() => doc = updated);
        if (!updated.issue.matchOk) {
          throw ApiException(matchFailMessage(updated.issue.match, 'Отпуск'));
        }
      }, successMessage: 'Отпуск сверен');

  Future<void> _matchReceive() => runProcess(() async {
        final raw = await widget.api.receiveMatch(widget.issueId);
        final updated = GoodsDocument.fromJson(raw);
        setState(() => doc = updated);
        if (!updated.receive.matchOk) {
          throw ApiException(matchFailMessage(updated.receive.match, 'Приёмка'));
        }
      }, successMessage: 'Приёмка сверена');

  Future<void> _startReceive() => runProcess(() async {
        final raw = await widget.api.receiveStart(widget.issueId);
        setState(() => doc = GoodsDocument.fromJson(raw));
      });

  Future<void> _fillStock() => runProcess(() async {
        final raw = await widget.api.fillReceiveFromStock(widget.issueId);
        setState(() => doc = GoodsDocument.fromJson(raw));
      });

  Future<void> _onSubmitted() async {
    await loadDocument();
    if (!mounted) return;
    setState(() {
      _mode = _PhaseMode.review;
    });
    final d = doc!;
    final match = _readyToMatch(d);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(match != null ? 'Можно сверить' : 'Сохранено'),
      ),
    );
  }

  Widget _buildReview({
    required String apiPhase,
    required String title,
    required GoodsDocumentPhase phaseData,
    required bool showMatch,
    required String? matchLabel,
    required Future<void> Function()? onMatch,
  }) {
    final canEdit = phaseData.canEditAdmin;
    return GoodsPhaseReviewScreen(
      api: widget.api,
      issueId: widget.issueId,
      phase: apiPhase,
      phaseTitle: title,
      isEmployee: false,
      eventName: doc?.eventName,
      embedded: true,
      onPop: _backToHub,
      showMatch: showMatch,
      matchLabel: matchLabel,
      matchOk: phaseData.matchOk,
      onMatch: onMatch,
      onEdit: canEdit
          ? () => setState(() {
                _mode = _PhaseMode.wizard;
              })
          : null,
      onRefresh: loadDocument,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (doc == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Отпуск и приёмка')),
        body: Center(child: loading ? const CircularProgressIndicator() : const Text('Нет данных')),
      );
    }

    final d = doc!;
    final matchCtx = _readyToMatch(d);
    final phaseKey = _phase ?? matchCtx?.apiPhase;

    if (_mode == _PhaseMode.wizard && phaseKey != null) {
      final phase = _phaseData(d, phaseKey);
      return GoodsLineWizardScreen(
        api: widget.api,
        issueId: widget.issueId,
        phase: phaseKey,
        isEmployee: false,
        phaseTitle: _phaseTitle(phaseKey),
        initialLines: [...phase.adminLines],
        pendingPhotos: pendingPhotos,
        embedded: true,
        eventName: d.eventName,
        onSaved: _onSubmitted,
        onPop: _backToHub,
      );
    }

    if (_mode == _PhaseMode.review && phaseKey != null) {
      final phase = _phaseData(d, phaseKey);
      final onMatch = phaseKey == 'issue' && d.actions.matchIssue
          ? _matchIssue
          : phaseKey == 'receive' && d.actions.matchReceive
              ? _matchReceive
              : null;
      return _buildReview(
        apiPhase: phaseKey,
        title: _phaseTitle(phaseKey),
        phaseData: phase,
        showMatch: onMatch != null,
        matchLabel: phaseKey == 'receive' ? 'Сверить приёмку' : 'Сверить отпуск',
        onMatch: onMatch,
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
              if (actions.startReceive)
                FilledButton(onPressed: _startReceive, child: const Text('Начать приёмку')),
              if (actions.fillReceiveStock)
                OutlinedButton(onPressed: _fillStock, child: const Text('Остатки площадки')),
            ],
          ),
          const SizedBox(height: 16),
          phaseHubTile(
            title: 'Отпуск',
            phase: d.issue,
            isEmployee: false,
            onTap: () => _openPhase('issue'),
          ),
          phaseHubTile(
            title: 'Приёмка',
            phase: d.receive,
            isEmployee: false,
            onTap: () => _openPhase('receive'),
          ),
        ],
      ),
    );
  }
}
