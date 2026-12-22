import 'package:flutter/material.dart';

List<int> paginate(
  String text,
  TextStyle style,
  double width,
  double height,
  TextScaler scale,
) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scale,
  )..layout(maxWidth: width);
  final starts = [0];
  double top = 0;
  for (final line in painter.computeLineMetrics()) {
    final y = line.baseline - line.ascent;
    if (line.baseline + line.descent - top > height - .5 && y > top + .1) {
      final i = painter
          .getPositionForOffset(Offset(0, y + line.height / 2))
          .offset;
      if (i > starts.last && i < text.length) {
        starts.add(i);
        top = y;
      }
    }
  }
  painter.dispose();
  return starts;
}

class PaperPages extends StatelessWidget {
  final Widget page;
  final String mode;
  final int direction;
  const PaperPages(this.page, this.mode, this.direction, {super.key});
  @override
  Widget build(BuildContext context) {
    if (mode == '无动画' || MediaQuery.disableAnimationsOf(context)) return page;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 230),
      layoutBuilder: (current, old) => Stack(
        fit: StackFit.expand,
        children: direction < 0 && mode == '覆盖'
            ? [?current, ...old]
            : [...old, ?current],
      ),
      transitionBuilder: (child, animation) => AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (ctx, item) {
          final entering = animation.status != AnimationStatus.reverse;
          final stationary =
              mode == '覆盖' && (direction > 0 ? !entering : entering);
          final distance = stationary
              ? 0.0
              : (1 - Curves.easeOutCubic.transform(animation.value)) *
                    direction *
                    (entering ? 1 : -1);
          return FractionalTranslation(
            translation: Offset(distance, 0),
            child: item,
          );
        },
      ),
      child: page,
    );
  }
}
