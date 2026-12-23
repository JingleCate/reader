import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/pages.dart';

void main() {
  for (final mode in ['覆盖', '平移', '无动画']) {
    testWidgets('$mode 拖动跟手、反向取消、左右翻页和边界', (t) async {
      final turns = <int>[];
      Widget deck({bool first = false}) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              height: 480,
              child: PaperPages(
                mode: mode,
                commit: turns.add,
                previous: first
                    ? null
                    : const ColoredBox(key: ValueKey(0), color: Colors.green),
                page: const ColoredBox(key: ValueKey(1), color: Colors.red),
                next: const ColoredBox(key: ValueKey(2), color: Colors.blue),
              ),
            ),
          ),
        ),
      );
      await t.pumpWidget(deck());
      final finder = find.byKey(const ValueKey(1));
      final start = t.getCenter(finder);
      final left = t.getTopLeft(finder).dx;
      final finger = await t.startGesture(start);
      await finger.moveBy(const Offset(-28, 0));
      await finger.moveBy(const Offset(-118, 0));
      await t.pump();
      if (mode != '无动画') expect(t.getTopLeft(finder).dx, lessThan(left - 80));
      await finger.moveBy(const Offset(110, 0));
      await t.pump(const Duration(milliseconds: 300));
      await finger.up();
      await t.pumpAndSettle();
      expect(turns, isEmpty);
      expect(t.getTopLeft(finder).dx, left);
      for (final d in [1, -1]) {
        final gesture = await t.startGesture(start);
        await gesture.moveBy(Offset(-30.0 * d, 0));
        await gesture.moveBy(Offset(-150.0 * d, 0));
        await gesture.up();
        await t.pumpAndSettle();
      }
      expect(turns, [1, -1]);
      await t.pumpWidget(deck(first: true));
      await t.drag(finder, const Offset(200, 0));
      await t.pumpAndSettle();
      expect(turns, [1, -1]);
    });
  }
}
