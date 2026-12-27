import 'package:flutter/material.dart';

// Keep the exact UTF-16 offsets used for anchors and page breaks.
TextSpan bodySpan(
  String text,
  TextStyle style,
  double gap, {
  Widget? Function(int)? imageAt,
  int headingEnd = 0,
}) {
  if (headingEnd > 0) {
    final end = headingEnd.clamp(0, text.length);
    return TextSpan(
      style: style,
      children: [
        TextSpan(
          text: text.substring(0, end),
          style: style.copyWith(
            fontSize: (style.fontSize ?? 19) + 5,
            fontWeight: FontWeight.w700,
            height: 2.2,
          ),
        ),
        bodySpan(
          text.substring(end),
          style,
          gap,
          imageAt: (n) => imageAt?.call(n + end),
        ),
      ],
    );
  }
  final spans = <InlineSpan>[];
  int start = 0;
  // Non-space glyphs retain their advance under Android paragraph justification.
  // Match the three UTF-16 units in DisplayText so pagination and anchors agree.
  for (final m in RegExp('\u2060　　|\u200b\n|\ufffc').allMatches(text)) {
    if (m[0] == '\ufffc') {
      final image = imageAt?.call(m.start);
      if (image == null) continue;
      if (m.start > start)
        spans.add(TextSpan(text: text.substring(start, m.start)));
      spans.add(
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: image),
      );
      start = m.end;
      continue;
    }
    final indent = m[0] == '\u2060　　';
    if (!indent && (gap <= 0 || m.start == 0 || text[m.start - 1] != '\n'))
      continue;
    if (m.start > start)
      spans.add(TextSpan(text: text.substring(start, m.start)));
    spans.add(
      indent
          ? const TextSpan(
              text: '田\u2060田',
              semanticsLabel: '　　',
              style: TextStyle(color: Colors.transparent, letterSpacing: 0),
            )
          : TextSpan(
              text: '\u200b\n',
              style: TextStyle(fontSize: gap, height: 1, letterSpacing: 0),
            ),
    );
    start = m.end;
  }
  spans.add(TextSpan(text: text.substring(start)));
  return TextSpan(style: style, children: spans);
}

List<int> paginate(
  String text,
  TextStyle style,
  double width,
  double height,
  TextScaler scale, {
  TextAlign align = TextAlign.start,
  double gap = 0,
  Map<int, String> pictures = const {},
  Size? imageSize,
  int headingEnd = 0,
}) {
  final painter = TextPainter(
    text: bodySpan(
      text,
      style,
      gap,
      headingEnd: headingEnd,
      imageAt: (offset) =>
          pictures.containsKey(offset) ? const SizedBox() : null,
    ),
    textDirection: TextDirection.ltr,
    textAlign: align,
    textScaler: scale,
  );
  if (pictures.isNotEmpty)
    painter.setPlaceholderDimensions([
      for (final _ in pictures.keys)
        PlaceholderDimensions(
          size: imageSize!,
          alignment: PlaceholderAlignment.middle,
        ),
    ]);
  painter.layout(maxWidth: width);
  final starts = [0];
  double top = 0;
  for (final line in painter.computeLineMetrics()) {
    final y = line.baseline - line.ascent;
    if (line.baseline + line.descent - top > height - .5 && y > top + .1) {
      final i = painter
          .getPositionForOffset(Offset(0, y + line.height / 2))
          .offset;
      if (gap > 0 && text.startsWith('\u200b\n', i)) continue;
      if (i > starts.last && i < text.length) {
        starts.add(i);
        top = y;
      }
    }
  }
  painter.dispose();
  return starts;
}

class PaperPages extends StatefulWidget {
  final Widget page;
  final Widget? previous, next;
  final String mode;
  final ValueChanged<int> commit;
  const PaperPages({
    super.key,
    required this.page,
    required this.previous,
    required this.next,
    required this.mode,
    required this.commit,
  });
  @override
  State<PaperPages> createState() => PaperPagesState();
}

class PaperPagesState extends State<PaperPages>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slide = AnimationController.unbounded(
    vsync: this,
  );
  bool dragging = false;
  double width = 1;
  bool available(int d) =>
      d > 0 ? widget.next != null : widget.previous != null;
  @override
  void didUpdateWidget(PaperPages old) {
    super.didUpdateWidget(old);
    if (old.page.key != widget.page.key || old.mode != widget.mode) {
      dragging = false;
      _slide.value = 0;
    }
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  Future<void> go(int d) async {
    if (_slide.isAnimating || dragging) return;
    if (!available(d)) {
      widget.commit(d);
      return;
    }
    await finish(d);
  }

  Future<void> finish(int d) async {
    final target = -d.toDouble();
    if (widget.mode != '无动画' && !MediaQuery.disableAnimationsOf(context)) {
      try {
        await _slide
            .animateTo(
              target,
              duration: Duration(
                milliseconds: ((target - _slide.value).abs() * 190)
                    .round()
                    .clamp(60, 200)
                    .toInt(),
              ),
              curve: Curves.easeOutCubic,
            )
            .orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (!mounted) return;
    _slide.value = 0;
    if (d != 0) widget.commit(d);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      width = box.maxWidth;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) {
          if (!_slide.isAnimating) dragging = true;
        },
        onHorizontalDragUpdate: (e) {
          if (!dragging) return;
          final x = (_slide.value + e.delta.dx / width)
              .clamp(-1.0, 1.0)
              .toDouble();
          _slide.value = available(x < 0 ? 1 : -1) ? x : 0;
        },
        onHorizontalDragCancel: () {
          if (dragging) {
            dragging = false;
            finish(0);
          }
        },
        onHorizontalDragEnd: (e) {
          if (!dragging) return;
          dragging = false;
          final v = e.primaryVelocity ?? 0;
          final x = _slide.value;
          final commit =
              x != 0 &&
              v * x.sign >= -240 &&
              (x.abs() >= .24 || v * x.sign > 450);
          finish(commit ? (x < 0 ? 1 : -1) : 0);
        },
        child: ClipRect(
          child: AnimatedBuilder(
            animation: _slide,
            builder: (context, _) {
              final x = _slide.value;
              final move =
                  widget.mode != '无动画' &&
                  !MediaQuery.disableAnimationsOf(context);
              if (x == 0 || !move) return widget.page;
              final forward = x < 0;
              final other = forward ? widget.next : widget.previous;
              if (other == null) return widget.page;
              final cover = widget.mode == '覆盖';
              Widget sheet(Widget child, double offset, bool shadow) =>
                  FractionalTranslation(
                    translation: Offset(offset, 0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        boxShadow: shadow
                            ? const [
                                BoxShadow(
                                  color: Color(0x26000000),
                                  blurRadius: 10,
                                ),
                              ]
                            : null,
                      ),
                      child: child,
                    ),
                  );
              final current = sheet(
                widget.page,
                cover && !forward ? 0 : x,
                forward && cover,
              );
              final adjacent = sheet(
                other,
                cover && forward ? 0 : x + (forward ? 1 : -1),
                !forward && cover,
              );
              return Stack(
                fit: StackFit.expand,
                children: forward ? [adjacent, current] : [current, adjacent],
              );
            },
          ),
        ),
      );
    },
  );
}
