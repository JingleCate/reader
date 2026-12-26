import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:forui/forui.dart' as f;
import '../lib/library.dart';
import '../lib/shelf.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/glass.dart';
import '../lib/chapter_drawer.dart';
import '../lib/reading.dart';

void main() {
  setUp(() {
    glassMode.value = '关闭';
  });
  tearDown(() {
    glassMode.value = '自动';
  });
  testWidgets('按卷折叠、搜索、定位和反向排列', (tester) async {
    final data = [
      for (int i = 0; i < 60; i++)
        (title: '章$i', resource: i < 30 ? '上卷' : '下卷', start: i, end: i + 1),
    ];
    await tester.pumpWidget(MaterialApp(home: ChapterDrawer('测试', data, 55)));
    await tester.pumpAndSettle();
    expect(find.text('章55'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '章11');
    await tester.pumpAndSettle();
    expect(find.text('上卷'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(ListView), matching: find.text('章11')),
      findsOneWidget,
    );
    await tester.tap(find.text('当前章节'));
    await tester.pumpAndSettle();
    expect(find.text('章55'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.tap(find.text('倒序'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('章59')).dy,
      lessThan(tester.getTopLeft(find.text('章58')).dy),
    );
    await tester.tap(find.text('下卷'));
    await tester.pumpAndSettle();
    expect(find.text('章59'), findsNothing);
    expect(find.text('上卷'), findsOneWidget);
  });
  testWidgets('玻璃工具栏开合不改变正文位置和滚动偏移', (tester) async {
    final scroll = ScrollController(initialScrollOffset: 135);
    addTearDown(scroll.dispose);
    final visible = ValueNotifier(false);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (ctx, show, _) => ReaderViewport(
              show,
              Column(
                children: [
                  const ReaderBar(title: '江上夜航', actions: [Icon(Icons.search)]),
                  const Spacer(),
                  Frost(
                    child: SizedBox(
                      width: 330,
                      height: 180,
                      child: BookSlider(37, (_) {}),
                    ),
                  ),
                ],
              ),
              ListView(
                controller: scroll,
                children: const [SizedBox(height: 1600, key: ValueKey('text'))],
              ),
            ),
          ),
        ),
      ),
    );
    final box = find.byKey(const ValueKey('text'));
    final before = tester.getRect(box);
    for (final mode in ['关闭', '轻量', '自动']) {
      glassMode.value = mode;
      for (final show in [true, false]) {
        visible.value = show;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 85));
        expect(tester.getRect(box), before);
        expect(scroll.offset, 135);
        await tester.pump(const Duration(milliseconds: 160));
      }
    }
  });

  testWidgets('小屏书架、设置、书籍详情与编辑保存', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('shelf_ui');
    final db = Library(dir);
    addTearDown(() {
      db.close();
      dir.deleteSync(recursive: true);
    });
    await t.runAsync(() async {
      await db.load();
      final file = await File('${dir.path}/江上夜航.txt').writeAsString('第一章 故事');
      final book = await db.add(XFile(file.path));
      await db.mark(book, 'utf8:0');
      db.prefer('glass', '自动');
    });
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: f.FLocalizations.localizationsDelegates,
        supportedLocales: f.FLocalizations.supportedLocales,
        builder: (ctx, child) =>
            f.FTheme(data: f.FTheme.neutral.light.touch, child: child!),
        home: Bookshelf(db),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('继续阅读'), findsOneWidget);
    Future<void> press(Finder f) async {
      await t.tap(f);
      await t.pumpAndSettle();
    }

    final bar = find.ancestor(
      of: find.text('设置'),
      matching: find.byType(Frost),
    );
    expect(t.getSize(bar).width, 248);
    expect(t.getCenter(bar).dx, 180);
    expect(t.getSize(bar).height, greaterThanOrEqualTo(48));
    await press(find.text('设置'));
    expect(find.text('液态玻璃'), findsOneWidget);
    await press(find.text('应用外观'));
    expect(find.text('浅色'), findsOneWidget);
    await press(find.text('液态玻璃'));
    expect(find.text('玻璃强度'), findsOneWidget);
    expect(find.text('浅色'), findsNothing);
    await press(find.text('液态玻璃'));
    await press(find.text('字体与排版'));
    expect(find.text('更多排版设置'), findsOneWidget);
    await press(find.text('宋体'));
    await press(find.text('完成'));
    expect(db.pref('face', ''), '宋体');
    await press(find.text('书架'));
    await press(find.byTooltip('导入'));
    expect(find.text('可多选 TXT、EPUB、PDF'), findsOneWidget);
    expect(find.text('添加书籍 · 复制到应用内'), findsOneWidget);
    expect(find.text('复制到应用内'), findsOneWidget);
    expect(
      find.ancestor(of: find.text('扫描文件夹'), matching: find.byType(Frost)),
      findsOneWidget,
    );
    await press(find.byTooltip('关闭'));
    await press(find.text('文件夹'));
    expect(find.text('新建文件夹'), findsOneWidget);
    await press(find.text('全部书籍'));
    await press(find.byTooltip('书籍详情'));
    expect(find.byType(TextFormField), findsNothing);
    await t.ensureVisible(find.text('设置分组'));
    await press(find.text('设置分组'));
    await press(find.text('新建分组'));
    await t.enterText(find.byType(TextField), '历史');
    await press(find.text('保存'));
    expect(db.books.single.category, '历史');
    await press(find.byTooltip('书籍详情'));
    await t.ensureVisible(find.text('移动到文件夹'));
    await press(find.text('移动到文件夹'));
    await press(find.text('新建文件夹'));
    await press(find.text('未归类'));
    await t.enterText(find.byType(TextField), '小说');
    await press(find.text('保存'));
    expect(db.books.single.group, '小说');
    expect(db.books.single.category, '历史');
    await press(find.byTooltip('书籍详情'));
    await press(find.text('编辑'));
    expect(find.byType(TextFormField), findsNWidgets(3));
    await t.enterText(find.byType(TextFormField).first, '渡口');
    await press(find.text('保存'));
    expect(db.books.single.title, '渡口');
  });

  testWidgets('全书进度条随手指移动，仅松手时提交一次跳转', (t) async {
    final targets = <double>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 320, child: BookSlider(50, targets.add)),
          ),
        ),
      ),
    );
    final slider = find.byType(Slider);
    final gesture = await t.startGesture(t.getCenter(slider));
    await gesture.moveBy(const Offset(72, 0));
    await t.pump();
    expect(targets, isEmpty);
    expect(t.widget<Slider>(slider).value, greaterThan(50));
    await gesture.up();
    await t.pumpAndSettle();
    expect(targets.single, inInclusiveRange(51, 100));
  });
}
