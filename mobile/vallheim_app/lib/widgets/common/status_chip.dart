import 'package:flutter/material.dart';

class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    this.tone = StatusChipTone.neutral,
    this.compact = true,
  });

  final String label;
  final StatusChipTone tone;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (tone) {
      StatusChipTone.success => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      StatusChipTone.active => (scheme.primaryContainer, scheme.onPrimaryContainer),
      StatusChipTone.warning => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      StatusChipTone.neutral => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
    };

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

enum StatusChipTone { success, active, warning, neutral }

StatusChipTone eventStatusTone(String status) => switch (status) {
      'active' => StatusChipTone.active,
      'closed' => StatusChipTone.success,
      'confirmed' => StatusChipTone.warning,
      _ => StatusChipTone.neutral,
    };
