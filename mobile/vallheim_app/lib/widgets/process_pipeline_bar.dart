import 'package:flutter/material.dart';

import '../process/process_step.dart';

class ProcessPipelineBar extends StatelessWidget {
  const ProcessPipelineBar({super.key, required this.plan});

  final ProcessPlan plan;

  @override
  Widget build(BuildContext context) {
    if (plan.steps.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < plan.steps.length; i++) ...[
              if (i > 0) _Arrow(color: scheme.outlineVariant),
              _StepChip(step: plan.steps[i], scheme: scheme),
            ],
          ],
        ),
      ),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Icon(Icons.chevron_right_rounded, size: 18, color: color),
    );
  }
}

class _StepChip extends StatefulWidget {
  const _StepChip({required this.step, required this.scheme});

  final ProcessStep step;
  final ColorScheme scheme;

  @override
  State<_StepChip> createState() => _StepChipState();
}

class _StepChipState extends State<_StepChip> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
    if (widget.step.state == ProcessStepState.current) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant _StepChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.step.state == ProcessStepState.current && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (widget.step.state != ProcessStepState.current) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.step;
    final scheme = widget.scheme;
    final isCurrent = s.state == ProcessStepState.current;
    final isDone = s.state == ProcessStepState.done;

    Color numBg = scheme.surfaceContainerHighest;
    Color numFg = scheme.onSurfaceVariant;
    Color textColor = scheme.onSurfaceVariant;
    Color? bg;

    if (isDone) {
      numBg = scheme.primary;
      numFg = scheme.onPrimary;
      textColor = scheme.primary;
    } else if (isCurrent) {
      numBg = scheme.primary;
      numFg = scheme.onPrimary;
      textColor = scheme.onSurface;
      bg = scheme.surface;
    }

    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final scale = isCurrent ? 1.0 + _pulse.value * 0.02 : 1.0;
        return Transform.scale(scale: scale, child: child);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isCurrent
              ? [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.15 + _pulse.value * 0.1),
                    blurRadius: 8,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: numBg, shape: BoxShape.circle),
              child: Text(
                isDone ? '✓' : '${_index(context) + 1}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: numFg,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              s.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w500,
                color: textColor.withValues(alpha: isCurrent ? 1 : (isDone ? 1 : 0.55)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _index(BuildContext context) {
    final bar = context.findAncestorWidgetOfExactType<ProcessPipelineBar>();
    if (bar == null) return 0;
    return bar.plan.steps.indexOf(widget.step);
  }
}
