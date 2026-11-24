import 'dart:async';

import 'package:flutter/material.dart';

class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({
    super.key,
    required this.index,
    required this.child,
    this.duration = const Duration(milliseconds: 380),
    this.delayStep = const Duration(milliseconds: 55),
    this.maxDelay = const Duration(milliseconds: 320),
  });

  final int index;
  final Widget child;
  final Duration duration;
  final Duration delayStep;
  final Duration maxDelay;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;
  Timer? _startTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    final curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    _opacity = curve;
    _offset = Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(curve);

    final delayMs = (widget.index * widget.delayStep.inMilliseconds)
        .clamp(0, widget.maxDelay.inMilliseconds);
    if (delayMs == 0) {
      _controller.forward();
    } else {
      _startTimer = Timer(Duration(milliseconds: delayMs), () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _startTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _offset, child: widget.child),
    );
  }
}
