import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';
import '../../models/goods_document.dart';
import '../../process/goods_document_process.dart';
import '../../process/process_screen_mixin.dart';
import '../../utils/formatters.dart';
import '../../widgets/goods/goods_line_wizard_screen.dart';
import 'goods_document_mixin.dart';

/// Экран сотрудника: только свой ввод (wizard с фото). Без блоков директора.
class GoodsDocumentEmployeeScreen extends StatefulWidget {
  const GoodsDocumentEmployeeScreen({
    super.key,
    required this.api,
    required this.issueId,
  });

  final VallheimApi api;
  final int issueId;

  @override
  State<GoodsDocumentEmployeeScreen> createState() => _GoodsDocumentEmployeeScreenState();
}

class _GoodsDocumentEmployeeScreenState extends State<GoodsDocumentEmployeeScreen>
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
    if (d.issue.canEditEmp) {
      return (phase: d.issue, apiPhase: 'issue', title: 'Отпуск');
    }
    if (d.receive.canEditEmp) {
      return (phase: d.receive, apiPhase: 'receive', title: 'Приёмка');
    }
    return null;
  }

  String _statusHint(GoodsDocumentProcess process, GoodsDocument d) {
    if (process.completed) return 'Документ завершён, товар на складе.';
    if (process.onVenue) return 'Выезд идёт. Приёмка откроется после закрытия мероприятия.';
    if (d.activePhase == 'issue') {
      return 'Отпуск отправлен на сверку. Ожидайте склад.';
    }
    return 'Приёмка отправлена на сверку. Ожидайте склад.';
  }

  @override
  Widget build(BuildContext context) {
    if (doc == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Мой отпуск')),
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
        isEmployee: true,
        phaseTitle: editable.title,
        initialLines: [...editable.phase.empLines],
        pendingPhotos: pendingPhotos,
        embedded: true,
        subtitle: '${d.eventName} · ${d.employeeName}',
        onSaved: () async {
          await loadDocument();
          if (!mounted) return;
          final next = doc;
          if (next != null && _editable(next) == null) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Данные отправлены на сверку')),
            );
          }
        },
      );
    }

    final process = GoodsDocumentProcess(state: d.state, eventStatus: d.eventStatus);
    final lines = [
      if (d.issue.empLines.isNotEmpty) (title: 'Отпуск', phase: d.issue),
      if (d.receive.empLines.isNotEmpty) (title: 'Приёмка', phase: d.receive),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Мой отпуск'),
        actions: [IconButton(onPressed: loadDocument, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(d.eventName, style: Theme.of(context).textTheme.titleLarge),
          Text('${d.name} · ${issueStateRu(d.state)}'),
          const SizedBox(height: 8),
          Text(
            _statusHint(process, d),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 16),
          for (final block in lines)
            employeeLinesCard(title: block.title, phase: block.phase),
        ],
      ),
    );
  }
}
