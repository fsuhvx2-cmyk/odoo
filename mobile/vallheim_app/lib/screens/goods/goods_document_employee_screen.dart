import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';
import '../../models/goods_document.dart';
import '../../process/process_screen_mixin.dart';
import '../../utils/formatters.dart';
import '../../widgets/goods/goods_line_wizard_screen.dart';
import '../../widgets/goods/goods_phase_review_screen.dart';
import 'goods_document_mixin.dart';

enum _PhaseMode { hub, wizard, review }

/// Сотрудник: один экран на этап.
///
/// Пока этап можно править → [wizard] (ввод строк/фото).
/// После сверки / когда править нельзя → [review] (просмотр).
/// Назад из этапа → на мероприятие (не промежуточный hub).
class GoodsDocumentEmployeeScreen extends StatefulWidget {
  const GoodsDocumentEmployeeScreen({
    super.key,
    required this.api,
    required this.issueId,
    this.preferPhase,
  });

  final VallheimApi api;
  final int issueId;

  /// `issue` | `receive` — сразу открыть этап с экрана мероприятия.
  final String? preferPhase;

  @override
  State<GoodsDocumentEmployeeScreen> createState() =>
      _GoodsDocumentEmployeeScreenState();
}

class _GoodsDocumentEmployeeScreenState extends State<GoodsDocumentEmployeeScreen>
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
    final preferred = widget.preferPhase;
    if (preferred == 'issue' || preferred == 'receive') {
      _openPhase(preferred!);
      return;
    }
    final d = doc!;
    if (d.issue.canEditEmp ||
        d.state == 'draft' ||
        d.issue.empLines.isNotEmpty ||
        d.issue.matchOk) {
      _openPhase('issue');
      return;
    }
    if (d.receive.canEditEmp ||
        d.receive.empLines.isNotEmpty ||
        d.receive.matchOk ||
        d.receive.started) {
      _openPhase('receive');
    }
  }

  GoodsDocumentPhase _phaseData(GoodsDocument d, String apiPhase) {
    return apiPhase == 'receive' ? d.receive : d.issue;
  }

  String _phaseTitle(String apiPhase) =>
      apiPhase == 'receive' ? 'Приёмка' : 'Отпуск';

  bool _canEditPhase(GoodsDocument d, String apiPhase, GoodsDocumentPhase phase) {
    if (apiPhase == 'issue') {
      return phase.canEditEmp || d.state == 'draft';
    }
    return phase.canEditEmp;
  }

  bool _hasPhaseContent(GoodsDocumentPhase phase) {
    return phase.empLines.isNotEmpty || phase.matchOk;
  }

  /// Назад из wizard/review — сразу к мероприятию, без лишнего hub.
  void _leaveDocument() {
    if (!mounted) return;
    releaseGoodsMemory();
    Navigator.of(context).maybePop();
  }

  Future<void> _openPhase(String apiPhase) async {
    await loadDocument();
    if (!mounted || doc == null) return;
    final d = doc!;
    final phase = _phaseData(d, apiPhase);
    final canEdit = _canEditPhase(d, apiPhase, phase);
    final hasContent = _hasPhaseContent(phase);

    if (apiPhase == 'receive' &&
        !phase.started &&
        !hasContent &&
        !phase.canEditEmp) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Приёмка откроется после закрытия мероприятия'),
        ),
      );
      return;
    }

    // Правило: править можно → wizard; иначе при наличии данных → review.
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

  /// После сверки (poll / onSaved) — только просмотр.
  Future<void> _onMatchedOrSubmitted() async {
    await loadDocument();
    if (!mounted) return;
    setState(() => _mode = _PhaseMode.review);
  }

  @override
  Widget build(BuildContext context) {
    if (doc == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Мой отпуск')),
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
        isEmployee: true,
        phaseTitle: _phaseTitle(_phase!),
        initialLines: [...phase.empLines],
        pendingPhotos: pendingPhotos,
        embedded: true,
        eventName: d.eventName,
        onSaved: _onMatchedOrSubmitted,
        onPop: _leaveDocument,
      );
    }

    if (_mode == _PhaseMode.review && _phase != null) {
      return GoodsPhaseReviewScreen(
        api: widget.api,
        issueId: widget.issueId,
        phase: _phase!,
        phaseTitle: _phaseTitle(_phase!),
        isEmployee: true,
        eventName: d.eventName,
        embedded: true,
        onPop: _leaveDocument,
        // После сверки править нельзя — без кнопки «Изменить».
        onEdit: null,
        onRefresh: loadDocument,
      );
    }

    // Fallback hub: только если этап так и не открылся.
    return Scaffold(
      appBar: AppBar(
        title: const Text('Мой отпуск'),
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
          Text(d.eventName, style: Theme.of(context).textTheme.titleLarge),
          Text('${d.name} · ${issueStateRu(d.state)}'),
          const SizedBox(height: 16),
          phaseHubTile(
            title: 'Отпуск',
            phase: d.issue,
            isEmployee: true,
            onTap: () => _openPhase('issue'),
          ),
          phaseHubTile(
            title: 'Приёмка',
            phase: d.receive,
            isEmployee: true,
            onTap: () => _openPhase('receive'),
          ),
        ],
      ),
    );
  }
}
