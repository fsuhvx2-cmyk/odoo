import 'package:flutter/material.dart';

import '../../utils/formatters.dart';
import 'goods_lines_summary_screen.dart';

/// Таблица строк отпуска/приёмки: №, наименование, вес (г).
/// Зелёные — live-совпавшие; красные — расхождения сверки.
class GoodsLinesTable extends StatelessWidget {
  const GoodsLinesTable({
    super.key,
    required this.rows,
    this.selectedIndex,
    this.onRowTap,
    this.onRowLongPress,
    this.compact = false,
    this.showHeader = true,
  });

  final List<GoodsLineSummaryRow> rows;
  final int? selectedIndex;
  final ValueChanged<int>? onRowTap;
  final ValueChanged<int>? onRowLongPress;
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
                    final green = row.matched && !row.unmatched;
                    final red = row.unmatched;

                    Color? fg;
                    if (red) {
                      fg = theme.colorScheme.error;
                    } else if (green) {
                      fg = Colors.green.shade800;
                    } else if (selected) {
                      fg = theme.colorScheme.primary;
                    }

                    final nameStyle = theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: selected || green || red ? FontWeight.w600 : null,
                      color: fg,
                    );

                    Color? bg;
                    if (selected && red) {
                      bg = theme.colorScheme.errorContainer.withValues(alpha: 0.45);
                    } else if (selected && green) {
                      bg = Colors.green.withValues(alpha: 0.22);
                    } else if (selected) {
                      bg = theme.colorScheme.primaryContainer.withValues(alpha: 0.35);
                    } else if (green) {
                      bg = Colors.green.withValues(alpha: 0.14);
                    } else if (red) {
                      bg = theme.colorScheme.errorContainer.withValues(alpha: 0.22);
                    }

                    final tile = Padding(
                      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: _numWidth,
                            child: green
                                ? Icon(
                                    Icons.check_circle,
                                    size: 20,
                                    color: Colors.green.shade700,
                                  )
                                : Text(
                                    red ? '!' : '${index + 1}',
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: fg ?? theme.colorScheme.onSurfaceVariant,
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
                                fontWeight: selected || green || red ? FontWeight.w600 : null,
                                color: fg,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );

                    if (onRowTap == null && onRowLongPress == null) return tile;

                    return Material(
                      color: bg ?? Colors.transparent,
                      child: InkWell(
                        onTap: onRowTap == null ? null : () => onRowTap!(index),
                        onLongPress:
                            onRowLongPress == null ? null : () => onRowLongPress!(index),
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
