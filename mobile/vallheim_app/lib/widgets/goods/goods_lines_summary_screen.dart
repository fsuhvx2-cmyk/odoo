import 'package:flutter/material.dart';

import '../../utils/formatters.dart';
import 'goods_lines_table.dart';

class GoodsLineSummaryRow {
  const GoodsLineSummaryRow({
    required this.name,
    required this.grams,
    this.note,
    this.unmatched = false,
    this.matched = false,
    this.productId,
    this.matchStatus,
    this.adminGrams,
    this.empGrams,
    this.empLineId,
    this.photoLineId,
    this.ownIndex,
  });

  final String name;
  final int grams;
  final String? note;
  final bool unmatched;
  /// Live-сопоставление: пара найдена → зелёная подсветка.
  final bool matched;
  /// Для красных строк сверки — просмотр деталей / фото сотрудника.
  final int? productId;
  final String? matchStatus;
  final int? adminGrams;
  final int? empGrams;
  final int? empLineId;
  /// Откуда грузить фото в просмотрщике (обычно строка сотрудника).
  final int? photoLineId;
  /// Индекс в своём списке строк (null = чужая «лишняя» строка снизу).
  final int? ownIndex;
}

class GoodsLinesSummaryScreen extends StatelessWidget {
  const GoodsLinesSummaryScreen({
    super.key,
    required this.title,
    required this.rows,
    required this.totalGrams,
    this.selectedIndex,
    this.selectable = false,
  });

  final String title;
  final List<GoodsLineSummaryRow> rows;
  final int totalGrams;
  final int? selectedIndex;
  final bool selectable;

  static Future<int?> open(
    BuildContext context, {
    required String title,
    required List<GoodsLineSummaryRow> rows,
    required int totalGrams,
    int? selectedIndex,
    bool selectable = false,
  }) {
    return Navigator.of(context).push<int?>(
      MaterialPageRoute(
        builder: (_) => GoodsLinesSummaryScreen(
          title: title,
          rows: rows,
          totalGrams: totalGrams,
          selectedIndex: selectedIndex,
          selectable: selectable,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: rows.isEmpty
          ? const Center(child: Text('Пока нет записей'))
          : Column(
              children: [
                Material(
                  color: theme.colorScheme.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Итого: ${gramsInt.format(totalGrams)} г',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '${rows.length} поз.',
                          style: theme.textTheme.labelLarge,
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: GoodsLinesTable(
                    rows: rows,
                    selectedIndex: selectedIndex,
                    onRowTap: selectable
                        ? (index) => Navigator.pop(context, index)
                        : null,
                  ),
                ),
                if (selectable)
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Нажмите строку, чтобы вернуться к редактированию',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
