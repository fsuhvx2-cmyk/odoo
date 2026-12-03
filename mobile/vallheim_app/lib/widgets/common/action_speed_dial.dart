import 'package:flutter/material.dart';

class ActionSpeedDialItem {
  const ActionSpeedDialItem({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.emphasized = false,
    this.done = false,
    this.intervalStart = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool emphasized;
  /// Пройденный шаг пайплайна (галочка, приглушённый вид).
  final bool done;
  final double intervalStart;
}

class ActionSpeedDial extends StatefulWidget {
  const ActionSpeedDial({
    super.key,
    required this.actions,
    this.busy = false,
    this.complete = false,
  });

  final List<ActionSpeedDialItem> actions;
  final bool busy;
  /// Весь пайплайн завершён (расчёт зафиксирован).
  final bool complete;

  @override
  State<ActionSpeedDial> createState() => _ActionSpeedDialState();
}

class _ActionSpeedDialState extends State<ActionSpeedDial>
    with SingleTickerProviderStateMixin {
  bool _open = false;
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _open = !_open);
    if (_open) {
      _ctrl.forward();
    } else {
      _ctrl.reverse();
    }
  }

  void _close() {
    if (!_open) return;
    setState(() => _open = false);
    _ctrl.reverse();
  }

  Widget _action(ActionSpeedDialItem item) {
    final scheme = Theme.of(context).colorScheme;
    final curved = CurvedAnimation(
      parent: _ctrl,
      curve: Interval(item.intervalStart, 1.0, curve: Curves.easeOutCubic),
      reverseCurve:
          Interval(0.0, 1.0 - item.intervalStart, curve: Curves.easeInCubic),
    );
    final Color? bg;
    final Color? fg;
    if (item.done) {
      bg = Colors.green.shade600;
      fg = Colors.white;
    } else if (item.emphasized) {
      bg = scheme.primary;
      fg = scheme.onPrimary;
    } else {
      bg = null;
      fg = null;
    }

    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.12, 0.2),
          end: Offset.zero,
        ).animate(curved),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Material(
                elevation: 2,
                borderRadius: BorderRadius.circular(8),
                color: scheme.surface,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Text(
                    item.label,
                    softWrap: false,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: item.done
                          ? Colors.green.shade800
                          : item.onPressed == null
                              ? scheme.onSurfaceVariant
                              : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 56,
                height: 40,
                child: Center(
                  child: FloatingActionButton.small(
                    heroTag: 'v-speed-${item.label}',
                    backgroundColor: bg,
                    foregroundColor: fg,
                    onPressed: item.onPressed == null || widget.busy
                        ? null
                        : () {
                            _close();
                            item.onPressed!();
                          },
                    child: Icon(
                      item.done ? Icons.check_rounded : item.icon,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        AnimatedBuilder(
          animation: _ctrl,
          builder: (context, child) {
            return ClipRect(
              child: Align(
                alignment: Alignment.bottomRight,
                heightFactor: _ctrl.value.clamp(0.0, 1.0),
                child: child,
              ),
            );
          },
          child: IgnorePointer(
            ignoring: !_open,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: widget.actions.map(_action).toList(),
            ),
          ),
        ),
        SizedBox(
          width: 56,
          height: 56,
          child: FloatingActionButton(
            heroTag: 'v-speed-root',
            tooltip: widget.complete
                ? 'Готово'
                : (_open ? 'Закрыть' : 'Действия'),
            backgroundColor: widget.complete ? Colors.green.shade600 : null,
            foregroundColor: widget.complete ? Colors.white : null,
            onPressed: widget.busy ? null : _toggle,
            child: AnimatedRotation(
              turns: _open ? 0.125 : 0,
              duration: const Duration(milliseconds: 220),
              child: Icon(
                _open
                    ? Icons.close
                    : (widget.complete
                        ? Icons.check_rounded
                        : Icons.apps),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
