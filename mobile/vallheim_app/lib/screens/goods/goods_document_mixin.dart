import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';
import '../../models/goods_document.dart';
import '../../process/process_screen_mixin.dart';
import '../../widgets/goods/goods_line_wizard_screen.dart';

mixin GoodsDocumentMixin<T extends StatefulWidget> on State<T>, ProcessScreenMixin<T> {
  VallheimApi get goodsApi;
  int get goodsIssueId;

  GoodsDocument? doc;
  bool loading = true;
  final Map<String, Uint8List> pendingPhotos = {};

  /// Выход с документа: сбросить локальные байты и LRU API-кэша превью.
  void releaseGoodsMemory() {
    pendingPhotos.clear();
    goodsApi.clearPhotoCache();
  }

  Future<void> loadDocument() async {
    setState(() => loading = true);
    try {
      final raw = await goodsApi.issueGet(goodsIssueId);
      if (!mounted) return;
      setState(() => doc = GoodsDocument.fromJson(raw));
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось открыть документ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> openLineWizard({
    required String phase,
    required GoodsDocumentPhase phaseData,
    required String title,
    required bool isEmployee,
  }) async {
    final lines = isEmployee ? phaseData.empLines : phaseData.adminLines;
    final changed = await GoodsLineWizardScreen.open(
      context,
      api: goodsApi,
      issueId: goodsIssueId,
      phase: phase,
      isEmployee: isEmployee,
      phaseTitle: title,
      initialLines: [...lines],
      pendingPhotos: pendingPhotos,
    );
    if (changed == true) await loadDocument();
  }

  Widget phaseHubTile({
    required String title,
    required GoodsDocumentPhase phase,
    required bool isEmployee,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final empCount = phase.empLines.length;
    final adminCount = phase.adminLines.length;
    final canOpen = isEmployee
        ? (phase.canEditEmp || empCount > 0 || phase.matchOk)
        : (phase.canEditAdmin || adminCount > 0 || empCount > 0 || phase.matchOk);

    final status = phase.matchOk
        ? 'Сверено'
        : empCount > 0 && adminCount > 0
            ? 'Сверить'
            : '—';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: canOpen ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      'склад $adminCount · сотрудник $empCount',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              Text(
                status,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: phase.matchOk ? Colors.green.shade700 : scheme.primary,
                    ),
              ),
              if (canOpen) ...[
                const SizedBox(width: 4),
                Icon(Icons.chevron_right_rounded, color: scheme.primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
