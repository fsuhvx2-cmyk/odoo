import 'package:flutter/material.dart';

/// Полоска позиции в wizard: текущая строка и интерактивные сегменты.
class GoodsLinePositionBar extends StatelessWidget {
  const GoodsLinePositionBar({
    super.key,
    required this.currentIndex,
    required this.slotCount,
    this.onSegmentTap,
  });

  /// 0-based; `slotCount - 1` — слот «новая строка».
  final int currentIndex;
  final int slotCount;
  final ValueChanged<int>? onSegmentTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final position = currentIndex + 1;
    final total = slotCount;
    final fill = total <= 0 ? 0.0 : position / total;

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
                  'Строка $position из $total',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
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
            if (slotCount > 1) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < slotCount; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: _Segment(
                        index: i,
                        selected: i == currentIndex,
                        isNewSlot: i == slotCount - 1,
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
    required this.isNewSlot,
    this.onTap,
  });

  final int index;
  final bool selected;
  final bool isNewSlot;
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
      message: isNewSlot ? 'Новая строка' : 'Строка ${index + 1}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: child,
      ),
    );
  }
}
