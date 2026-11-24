import 'package:flutter/material.dart';

class ScreenLayout {
  ScreenLayout._();

  static const double phoneShortestSide = 600;
  static const double contentMaxWidth = 1100;

  static bool isPhone(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide < phoneShortestSide;

  static double? pageMaxWidth(BuildContext context) {
    if (isPhone(context)) return null;
    return contentMaxWidth;
  }
}

class AdaptivePage extends StatelessWidget {
  const AdaptivePage({
    super.key,
    required this.child,
    this.padding,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final maxWidth = ScreenLayout.pageMaxWidth(context);
    Widget body = child;
    if (padding != null) {
      body = Padding(padding: padding!, child: body);
    }
    if (maxWidth == null) return body;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(width: double.infinity, child: body),
      ),
    );
  }
}
