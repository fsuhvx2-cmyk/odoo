import 'package:flutter/material.dart';

/// Тонкая зелёная полоска — примерная позиция в списке строк.
class GoodsPositionHintBar extends StatefulWidget {
  const GoodsPositionHintBar({
    super.key,
    required this.progress,
  });

  final double progress;

  @override
  State<GoodsPositionHintBar> createState() => _GoodsPositionHintBarState();
}

class _GoodsPositionHintBarState extends State<GoodsPositionHintBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fill = widget.progress.clamp(0.0, 1.0);
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final glow = 0.55 + _pulse.value * 0.45;
        return ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 4,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: Colors.green.shade100.withValues(alpha: 0.35)),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: fill <= 0 ? 0.02 : fill,
                  child: ColoredBox(
                    color: Colors.green.shade400.withValues(alpha: glow),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
