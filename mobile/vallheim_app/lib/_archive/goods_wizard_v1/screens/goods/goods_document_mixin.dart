import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';
import '../../media/photo_gallery.dart';
import '../../models/goods_document.dart';
import '../../process/process_screen_mixin.dart';
import '../../utils/formatters.dart';
import '../../utils/product_name.dart';
import '../../widgets/goods/goods_line_wizard_screen.dart';
import '../../widgets/goods/goods_lines_summary_screen.dart';
import '../../widgets/goods/goods_lines_table.dart';

mixin GoodsDocumentMixin<T extends StatefulWidget> on State<T>, ProcessScreenMixin<T> {
  VallheimApi get goodsApi;
  int get goodsIssueId;

  GoodsDocument? doc;
  bool loading = true;
  final Map<String, Uint8List> pendingPhotos = {};

  Future<void> loadDocument() async {
    setState(() => loading = true);
    try {
      final raw = await goodsApi.issueGet(goodsIssueId);
      setState(() => doc = GoodsDocument.fromJson(raw));
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String? localKey(Map<String, dynamic> line) => line['_local_key']?.toString();

  Uint8List? linePhotoBytes(Map<String, dynamic> line) {
    final key = localKey(line);
    if (key != null && pendingPhotos.containsKey(key)) return pendingPhotos[key];
    return null;
  }

  Future<void> openLineWizard({
    required String phase,
    required GoodsDocumentPhase phaseData,
    required String title,
  }) async {
    final changed = await GoodsLineWizardScreen.open(
      context,
      api: goodsApi,
      issueId: goodsIssueId,
      phase: phase,
      isEmployee: false,
      phaseTitle: title,
      initialLines: [...phaseData.adminLines],
      pendingPhotos: pendingPhotos,
    );
    if (changed == true) await loadDocument();
  }

  Widget empPhotoLeading(Map<String, dynamic> line) {
    final local = linePhotoBytes(line);
    if (local != null) {
      return MemoryPhotoThumb(bytes: local, allBytes: [local], index: 0, size: 48);
    }
    if (line['has_photo'] == true && line['id'] != null) {
      return OdooPhotoThumb(
        lineId: line['id'] as int,
        loadPhoto: goodsApi.issueLinePhoto,
        size: 48,
      );
    }
    return const Icon(Icons.inventory_2_outlined);
  }

  Widget _totalBar({
    required String title,
    required List<Map<String, dynamic>> lines,
    required double totalG,
  }) {
    final rows = lines
        .map(
          (l) => GoodsLineSummaryRow(
            name: plainProductName(
              '${l['product_name'] ?? ''}',
              productId: l['product_id'] as int?,
            ),
            grams: toGramsInt((l['qty'] as num?)?.toDouble() ?? 0),
          ),
        )
        .toList();
    final totalInt = toGramsInt(totalG);

    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: rows.isEmpty
            ? null
            : () => GoodsLinesSummaryScreen.open(
                  context,
                  title: title,
                  rows: rows,
                  totalGrams: totalInt,
                ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text('Итого: ${gramsInt.format(totalInt)} г'),
              ),
              if (rows.isNotEmpty)
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget directorPhaseCard({
    required String title,
    required GoodsDocumentPhase phase,
    required String apiPhase,
    required bool showMatch,
  }) {
    final admin = [...phase.adminLines];
    final totalG = admin.fold<double>(0, (s, l) => s + ((l['qty'] as num?)?.toDouble() ?? 0));

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: Theme.of(context).textTheme.titleMedium),
                ),
                if (phase.matchOk)
                  const Icon(Icons.check_circle, color: Colors.green, size: 20),
              ],
            ),
            if (admin.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: _totalBar(title: title, lines: admin, totalG: totalG),
              ),
            if (phase.canEditAdmin)
              FilledButton.icon(
                onPressed: () => openLineWizard(
                  phase: apiPhase,
                  phaseData: phase,
                  title: title,
                ),
                icon: const Icon(Icons.edit_note),
                label: Text('Редактировать $title'),
              )
            else if (admin.isEmpty)
              Text(
                'Нет ваших строк',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (admin.isNotEmpty)
              SizedBox(
                height: (admin.length * 44.0 + 36).clamp(80, 220),
                child: GoodsLinesTable(
                  rows: admin
                      .map(
                        (l) => GoodsLineSummaryRow(
                          name: plainProductName(
                            '${l['product_name']}',
                            productId: l['product_id'] as int?,
                          ),
                          grams: toGramsInt((l['qty'] as num?)?.toDouble() ?? 0),
                        ),
                      )
                      .toList(),
                  compact: true,
                ),
              ),
            if (showMatch && phase.match.isNotEmpty) ...[
              const Divider(),
              Text('Сверка с сотрудником', style: Theme.of(context).textTheme.labelLarge),
              ...phase.match.map(
                (l) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${l['product_name']}'),
                  subtitle: Text(
                    'склад ${grams.format((l['qty_admin'] as num?)?.toDouble() ?? 0)} · '
                    'сотрудник ${grams.format((l['qty_employee'] as num?)?.toDouble() ?? 0)}',
                  ),
                  trailing: Text('${l['status']}'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget employeeLinesCard({
    required String title,
    required GoodsDocumentPhase phase,
  }) {
    final emp = [...phase.empLines];
    final totalG = emp.fold<double>(0, (s, l) => s + ((l['qty'] as num?)?.toDouble() ?? 0));

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (emp.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: _totalBar(title: title, lines: emp, totalG: totalG),
              ),
            ...emp.map(
              (l) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 48, child: empPhotoLeading(l)),
                title: Text(
                  plainProductName(
                    '${l['product_name']}',
                    productId: l['product_id'] as int?,
                  ),
                ),
                trailing: Text('${gramsInt.format(toGramsInt((l['qty'] as num?)?.toDouble() ?? 0))} г'),
              ),
            ),
            if (emp.isEmpty) const Text('Строк пока нет'),
          ],
        ),
      ),
    );
  }
}
