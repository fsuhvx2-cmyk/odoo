import 'package:flutter/material.dart';

/// Полоска позиции: режим «новая строка» или редактирование N из M.
class GoodsLinePositionBar extends StatelessWidget {
  const GoodsLinePositionBar({
    super.key,
    required this.lineCount,
    this.editingIndex,
    this.onSegmentTap,
  });

  final int lineCount;
  final int? editingIndex;
  final ValueChanged<int>? onSegmentTap;

  bool get _isNewLine => editingIndex == null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editing = !_isNewLine;
    final position = editing ? editingIndex! + 1 : 0;
    final fill = lineCount <= 0 || !editing ? 0.0 : position / lineCount;

    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  editing
                      ? 'Редактирование $position из $lineCount'
                      : 'Новая строка',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                if (editing)
                  Text(
                    '${(fill * 100).round()}%',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: fill.clamp(0.0, 1.0),
                minHeight: 6,
              ),
            ),
            if (lineCount > 0) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < lineCount; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: _Segment(
                        index: i,
                        selected: editingIndex == i,
                        onTap: onSegmentTap == null ? null : () => onSegmentTap!(i),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.index,
    required this.selected,
    this.onTap,
  });

  final int index;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = selected
        ? theme.colorScheme.primary
        : theme.colorScheme.outlineVariant;

    final child = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      height: selected ? 10 : 8,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
    );

    if (onTap == null) return child;

    return Tooltip(
      message: 'Строка ${index + 1}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: child,
      ),
    );
  }
}
