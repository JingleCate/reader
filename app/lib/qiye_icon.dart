import 'package:flutter/material.dart';

class QiyeIcon extends StatelessWidget {
  const QiyeIcon(this.size, {super.key});
  final double size;

  @override
  Widget build(BuildContext context) => Center(
    widthFactor: 1,
    heightFactor: 1,
    child: SizedBox.square(
      dimension: size,
      child: const CustomPaint(painter: _Swallow()),
    ),
  );
}

class _Swallow extends CustomPainter {
  const _Swallow();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 1254, size.height / 1254);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 1254, 1254),
        const Radius.circular(260),
      ),
      Paint()..color = Colors.white,
    );
    canvas.drawPath(
      Path()
        ..moveTo(254, 330)
        ..cubicTo(398, 319, 578, 397, 613, 490)
        ..lineTo(613, 702)
        ..lineTo(287, 574)
        ..close()
        ..moveTo(631, 490)
        ..cubicTo(685, 385, 831, 320, 932, 330)
        ..cubicTo(905, 415, 892, 478, 880, 560)
        ..lineTo(631, 702)
        ..close(),
      Paint()..color = const Color(0xff8486F9),
    );
    canvas.drawPath(
      Path()
        ..moveTo(287, 574)
        ..cubicTo(418, 554, 560, 618, 618, 699)
        ..quadraticBezierTo(623, 706, 630, 698)
        ..cubicTo(694, 613, 797, 572, 864, 564)
        ..cubicTo(884, 561, 891, 537, 905, 516)
        ..cubicTo(934, 473, 975, 478, 1003, 491)
        ..quadraticBezierTo(1009, 495, 1018, 494)
        ..lineTo(1046, 495)
        ..cubicTo(968, 540, 941, 611, 890, 671)
        ..cubicTo(833, 743, 768, 772, 701, 798)
        ..cubicTo(558, 853, 451, 961, 338, 989)
        ..cubicTo(396, 931, 473, 877, 529, 833)
        ..cubicTo(548, 815, 523, 818, 497, 823)
        ..cubicTo(398, 843, 339, 857, 300, 848)
        ..cubicTo(393, 828, 517, 784, 565, 746)
        ..quadraticBezierTo(576, 735, 562, 726)
        ..cubicTo(498, 678, 417, 652, 346, 643)
        ..quadraticBezierTo(287, 636, 287, 574)
        ..close(),
      Paint()..color = const Color(0xff4322A6),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Swallow oldDelegate) => false;
}
