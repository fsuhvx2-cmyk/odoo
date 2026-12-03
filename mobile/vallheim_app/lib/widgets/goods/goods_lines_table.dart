import 'package:flutter/material.dart';

import '../../utils/formatters.dart';
import 'goods_lines_summary_screen.dart';

/// Таблица строк отпуска/приёмки: №, наименование, вес (г).
class GoodsLinesTable extends StatelessWidget {
  const GoodsLinesTable({
    super.key,
    required this.rows,
    this.selectedIndex,
    this.onRowTap,
    this.compact = false,
    this.showHeader = true,
  });

  final List<GoodsLineSummaryRow> rows;
  final int? selectedIndex;
  final ValueChanged<int>? onRowTap;
  final bool compact;
  final bool showHeader;

  static const _numWidth = 36.0;
  static const _gramsWidth = 72.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vPad = compact ? 8.0 : 12.0;
    final hPad = compact ? 12.0 : 16.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader)
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, compact ? 4 : 8, hPad, 4),
            child: Row(
              children: [
                SizedBox(
                  width: _numWidth,
                  child: Text(
                    '№',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    'Наименование',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SizedBox(
                  width: _gramsWidth,
                  child: Text(
                    'Вес, г',
                    textAlign: TextAlign.right,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (showHeader) const Divider(height: 1),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    'Пока нет записей',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    final selected = selectedIndex == index;
                    final nameStyle = theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: selected || row.unmatched ? FontWeight.w600 : null,
                      color: row.unmatched ? theme.colorScheme.error : null,
                    );
                    final tile = Padding(
                      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: _numWidth,
                            child: Text(
                              row.unmatched ? '!' : '${index + 1}',
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: row.unmatched
                                    ? theme.colorScheme.error
                                    : selected
                                        ? theme.colorScheme.primary
                                        : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(row.name, style: nameStyle),
                                if (row.note != null && row.note!.isNotEmpty)
                                  Text(
                                    row.note!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: _gramsWidth,
                            child: Text(
                              gramsInt.format(row.grams),
                              textAlign: TextAlign.right,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontFeatures: const [FontFeature.tabularFigures()],
                                fontWeight: selected || row.unmatched ? FontWeight.w600 : null,
                                color: row.unmatched ? theme.colorScheme.error : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );

                    if (onRowTap == null) return tile;

                    return Material(
                      color: selected
                          ? (row.unmatched
                              ? theme.colorScheme.errorContainer.withValues(alpha: 0.45)
                              : theme.colorScheme.primaryContainer.withValues(alpha: 0.35))
                          : Colors.transparent,
                      child: InkWell(
                        onTap: () => onRowTap!(index),
                        child: tile,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
