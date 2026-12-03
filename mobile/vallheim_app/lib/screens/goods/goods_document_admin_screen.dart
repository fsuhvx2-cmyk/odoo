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

/// Директор/склад: один экран на этап.
///
/// Пока этап можно править → [wizard] (ввод + «Сверить»).
/// После сверки / когда править нельзя → [review] (только просмотр).
/// [hub] — выбор этапа и действия приёмки; назад из этапа ведёт сюда.
class GoodsDocumentAdminScreen extends StatefulWidget {
  const GoodsDocumentAdminScreen({
    super.key,
    required this.api,
    required this.issueId,
  });

  final VallheimApi api;
  final int issueId;

  @override
  State<GoodsDocumentAdminScreen> createState() =>
      _GoodsDocumentAdminScreenState();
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

  @override
  void dispose() {
    releaseGoodsMemory();
    super.dispose();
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
      return;
    }
    // Уже проведено — сразу просмотр актуального этапа.
    if (d.issue.matchOk || d.issue.adminLines.isNotEmpty) {
      _openPhase('issue');
      return;
    }
    if (d.receive.matchOk || d.receive.adminLines.isNotEmpty) {
      _openPhase('receive');
    }
  }

  GoodsDocumentPhase _phaseData(GoodsDocument d, String apiPhase) {
    return apiPhase == 'receive' ? d.receive : d.issue;
  }

  String _phaseTitle(String apiPhase) =>
      apiPhase == 'receive' ? 'Приёмка' : 'Отпуск';

  bool _hasPhaseContent(GoodsDocumentPhase phase) {
    return phase.adminLines.isNotEmpty ||
        phase.empLines.isNotEmpty ||
        phase.matchOk;
  }

  Future<void> _backToHub() async {
    // Подтянуть свежие строки — иначе повторный вход в wizard сотрёт сервер stale-снимком.
    await loadDocument();
    if (!mounted) return;
    // Hub ещё внутри документа — pending не чистим (могут догрузить фото).
    setState(() {
      _phase = null;
      _mode = _PhaseMode.hub;
    });
  }

  Future<void> _openPhase(String apiPhase) async {
    await loadDocument();
    if (!mounted || doc == null) return;
    final d = doc!;
    final phase = _phaseData(d, apiPhase);
    final canEdit = phase.canEditAdmin;
    final hasContent = _hasPhaseContent(phase);

    if (apiPhase == 'receive' &&
        !phase.started &&
        !hasContent &&
        !canEdit) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Приёмка — после закрытия мероприятия')),
      );
      return;
    }

    // Правило: править можно → wizard; иначе при данных → review.
    // Сверка только на wizard — без второго «Сверить» на review.
    if (canEdit) {
      setState(() {
        _phase = apiPhase;
        _mode = _PhaseMode.wizard;
      });
      return;
    }

    if (hasContent || phase.started) {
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

  Future<void> _startReceive() => runProcess(() async {
        final raw = await widget.api.receiveStart(widget.issueId);
        setState(() => doc = GoodsDocument.fromJson(raw));
        if (!mounted) return;
        _openPhase('receive');
      });

  Future<void> _fillStock() => runProcess(() async {
        final raw = await widget.api.fillReceiveFromStock(widget.issueId);
        setState(() => doc = GoodsDocument.fromJson(raw));
        if (!mounted) return;
        if (_phase == 'receive' || doc?.receive.canEditAdmin == true) {
          _openPhase('receive');
        }
      });

  /// После успешной сверки на wizard — только просмотр.
  Future<void> _onMatched() async {
    await loadDocument();
    if (!mounted) return;
    setState(() => _mode = _PhaseMode.review);
  }

  @override
  Widget build(BuildContext context) {
    if (doc == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Отпуск и приёмка')),
        body: Center(
          child: loading
              ? const CircularProgressIndicator()
              : const Text('Нет данных'),
        ),
      );
    }

    final d = doc!;

    if (_mode == _PhaseMode.wizard && _phase != null) {
      final phase = _phaseData(d, _phase!);
      return GoodsLineWizardScreen(
        api: widget.api,
        issueId: widget.issueId,
        phase: _phase!,
        isEmployee: false,
        phaseTitle: _phaseTitle(_phase!),
        initialLines: [...phase.adminLines],
        pendingPhotos: pendingPhotos,
        embedded: true,
        eventName: d.eventName,
        onSaved: _onMatched,
        onPop: _backToHub,
      );
    }

    if (_mode == _PhaseMode.review && _phase != null) {
      return GoodsPhaseReviewScreen(
        api: widget.api,
        issueId: widget.issueId,
        phase: _phase!,
        phaseTitle: _phaseTitle(_phase!),
        isEmployee: false,
        eventName: d.eventName,
        embedded: true,
        onPop: _backToHub,
        // Сверка уже была на wizard; review — только просмотр.
        showMatch: false,
        onMatch: null,
        onEdit: null,
        onRefresh: loadDocument,
      );
    }

    final process =
        GoodsDocumentProcess(state: d.state, eventStatus: d.eventStatus);
    final actions = d.actions;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Отпуск и приёмка'),
        actions: [
          IconButton(
            onPressed: loadDocument,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(d.name, style: Theme.of(context).textTheme.titleLarge),
          Text('${d.eventName} · ${d.employeeName}'),
          Text(
            issueStateRu(d.state),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          if (d.state != 'cancel') ProcessPipelineBar(plan: process.plan),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (actions.startReceive)
                FilledButton(
                  onPressed: _startReceive,
                  child: const Text('Начать приёмку'),
                ),
              if (actions.fillReceiveStock)
                OutlinedButton(
                  onPressed: _fillStock,
                  child: const Text('Остатки площадки'),
                ),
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
