import 'package:flutter/material.dart';

class ResponsiveLayout {
  static bool isTablet(BuildContext context) => MediaQuery.sizeOf(context).width >= 600;
  static bool isDesktop(BuildContext context) => MediaQuery.sizeOf(context).width >= 840;

  static int gridCount(
    BuildContext context, {
    int mobile = 2,
    int tablet = 3,
    int desktop = 4,
    int wide = 5,
  }) {
    final w = MediaQuery.sizeOf(context).width;
    if (w >= 1300) return wide;
    if (w >= 960) return desktop;
    if (w >= 600) return tablet;
    return mobile;
  }
}

/// Centers content with a clean maxWidth on desktop/laptop screens while
/// leaving mobile (< 840px) completely untouched.
class ResponsiveContainer extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ResponsiveContainer({
    super.key,
    required this.child,
    this.maxWidth = 1200,
  });

  @override
  Widget build(BuildContext context) {
    if (!ResponsiveLayout.isDesktop(context)) {
      return child;
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
