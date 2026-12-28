import '../lib/main.dart' show readerDelegates;
import '../lib/appearance.dart';
import '../lib/pages.dart';
import '../lib/typeset.dart';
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
  testWidgets('中文环境反复打开阅读菜单、底部面板和确认框', (t) async {
    for (final locale in [
      const Locale('zh', 'CN'),
      const Locale('zh', 'TW'),
      const Locale('en'),
    ]) {
      await t.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: readerDelegates,
          supportedLocales: f.FLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ReaderBar(
                onBack: () {},
                actions: [
                  TextButton(
                    onPressed: () => qiyeSheet<void>(
                      context: ctx,
                      title: '阅读工具',
                      builder: (panel) => TextButton(
                        onPressed: () => showDialog<void>(
                          context: panel,
                          builder: (dialog) => QiyeDialog(
                            title: const Text('提示'),
                            content: const Text('确认操作'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialog),
                                child: const Text('取消'),
                              ),
                            ],
                          ),
                        ),
                        child: const Text('打开提示'),
                      ),
                    ),
                    child: const Text('更多'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.getSize(find.byType(BackButton)).height, lessThan(80));
      for (int i = 0; i < 3; i++) {
        for (final target in [
          find.text('更多'),
          find.text('打开提示'),
          find.text('取消'),
          find.byTooltip('关闭'),
        ]) {
          await t.tap(target);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          expect(find.byType(ErrorWidget), findsNothing);
        }
        expect(find.byType(BottomSheet), findsNothing);
      }
    }
  });
  testWidgets('菜单开启时左右点击只关闭菜单，按钮仍可操作', (t) async {
    int dismiss = 0, turns = 0, actions = 0;
    await t.pumpWidget(
      MaterialApp(
        home: ReaderViewport(
          true,
          Center(
            child: TextButton(
              onPressed: () => actions++,
              child: const Text('排版'),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => turns++,
          ),
          onDismiss: () => dismiss++,
        ),
      ),
    );
    await t.tapAt(const Offset(16, 200));
    await t.tapAt(const Offset(780, 200));
    await t.tap(find.text('排版'));
    expect([dismiss, turns, actions], [2, 0, 1]);
  });

  test('全局排版、纸张、手势和亮度在切书与重启后保持一致', () async {
    final dir = await Directory.systemTemp.createTemp('global_reader');
    addTearDown(() => dir.delete(recursive: true));
    final db = Library(dir);
    await db.load();
    final settings = Appearance(db),
        txt = Appearance(db),
        epub = Appearance(db);
    expect(settings.size, 19);
    txt
      ..size = 23
      ..line = 1.85
      ..gap = 7
      ..spacing = .75
      ..margin = 17
      ..vertical = 13
      ..indent = true
      ..bold = true
      ..font = '宋体'
      ..header = false
      ..footer = false
      ..save();
    expect(settings.size, 23);
    expect(epub.line, 1.85);
    epub
      ..theme = 2
      ..light = .43
      ..mode = '平移'
      ..zone = '仅手势'
      ..volume = true
      ..save();
    expect(txt.theme, 2);
    expect(settings.mode, '平移');
    db.close();
    final reopened = Library(dir);
    await reopened.load();
    final p = Appearance(reopened);
    expect(
      [
        p.size,
        p.line,
        p.gap,
        p.spacing,
        p.margin,
        p.vertical,
        p.indent,
        p.bold,
        p.font,
        p.header,
        p.footer,
        p.theme,
        p.light,
        p.mode,
        p.zone,
        p.volume,
      ],
      [
        23,
        1.85,
        7,
        .75,
        17,
        13,
        true,
        true,
        '宋体',
        false,
        false,
        2,
        .43,
        '平移',
        '仅手势',
        true,
      ],
    );
    reopened.close();
  });

  testWidgets('段距、两端对齐缩进、分页和小数值', (t) async {
    expect(Appearance.decimal(17.99999999), '18');
    expect(Appearance.decimal(1.849999999), '1.85');
    const style = TextStyle(fontSize: 20, height: 1.5);
    final doc = DisplayText('测试一\n\n测试二', clean: true, gap: true, indent: true);
    for (final gap in [4.0, 12.0, 24.0]) {
      final span = bodySpan(doc.text, style, gap);
      final painter = TextPainter(
        text: span,
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.justify,
      )..layout(maxWidth: 300);
      final lines = painter.computeLineMetrics();
      expect(lines.length, 3);
      expect(lines[1].height, closeTo(gap, 1));
      expect(
        painter
            .getOffsetForCaret(
              TextPosition(offset: doc.text.indexOf('测')),
              Rect.zero,
            )
            .dx,
        greaterThanOrEqualTo(39),
      );
      expect(
        paginate(
          doc.text,
          style,
          300,
          63,
          TextScaler.noScaling,
          align: TextAlign.justify,
          gap: gap,
        ),
        [0, doc.text.lastIndexOf('\u2060')],
      );
      painter.dispose();
    }
  });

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
    await tester.tap(find.text('收起本卷'));
    await tester.pumpAndSettle();
    expect(find.text('章55'), findsNothing);
    expect(find.text('展开本卷'), findsOneWidget);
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
                  const ReaderBar(actions: [Icon(Icons.search)]),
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
        locale: const Locale('zh', 'CN'),
        localizationsDelegates: readerDelegates,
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
    expect(
      t.getRect(find.byType(ListView).first).bottom,
      greaterThan(t.getRect(bar).bottom),
    );
    expect(find.text('液态玻璃'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('液态玻璃')).dy,
      greaterThan(t.getTopLeft(find.text('书架布局')).dy),
    );
    expect(find.text('浅色'), findsOneWidget);
    await press(find.text('浅色'));
    expect(db.pref('themeName', ''), '浅色');
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('启动页面'), findsNothing);
    expect(find.text('外观和布局'), findsOneWidget);
    await press(find.text('列表'));
    expect(db.pref('layout', ''), 'list');
    await press(find.text('三列网格'));
    expect(db.pref('layout', ''), 'grid');
    await t.ensureVisible(find.text('字体与排版'));
    await t.pumpAndSettle();
    await press(find.text('字体与排版'));
    expect(find.text('更多排版设置'), findsOneWidget);
    final buttons = find.byIcon(f.FLucideIcons.plus);
    expect(buttons, findsNWidgets(3));
    for (int i = 1; i < 3; i++) {
      expect(
        t.getRect(buttons.at(i)).top - t.getRect(buttons.at(i - 1)).bottom,
        greaterThanOrEqualTo(10),
      );
    }
    await press(find.text('宋体'));
    await press(find.text('完成'));
    expect(db.pref('face', ''), '宋体');
    await press(find.text('字体与排版'));
    await press(find.text('更多排版设置'));
    expect(find.text('段间距'), findsOneWidget);
    expect(find.text('字重'), findsOneWidget);
    for (final title in ['亮度', '翻页', '点击区域', '两端对齐', '段间空一行']) {
      expect(find.text(title), findsNothing);
    }
    await press(find.text('完成'));
    await t.drag(find.byType(ListView).first, const Offset(0, -1500));
    await t.pumpAndSettle();
    expect(t.getRect(find.text('关于栖页')).bottom, lessThan(t.getRect(bar).top));
    await press(find.text('书架'));
    final shelfView = t.getRect(find.byType(CustomScrollView).first);
    expect(shelfView.top, lessThan(t.getRect(find.byTooltip('导入')).top));
    await press(find.byTooltip('搜索'));
    await t.enterText(find.byType(TextField), '夜航');
    await t.pumpAndSettle();
    expect(find.byType(Cover), findsOneWidget);
    await press(find.byIcon(f.FLucideIcons.arrowLeft));
    for (var n = 0; n < 3; n++) {
      await press(find.byTooltip('书籍排序'));
      expect(find.text('最近阅读'), findsOneWidget);
      await press(find.byTooltip('关闭'));
    }
    await press(find.byTooltip('导入'));
    expect(find.text('可多选 TXT、EPUB、PDF'), findsOneWidget);
    expect(find.text('添加书籍'), findsOneWidget);
    expect(find.text('导入方式'), findsNothing);
    expect(
      find.ancestor(of: find.text('扫描文件夹'), matching: find.byType(Frost)),
      findsOneWidget,
    );
    await press(find.byTooltip('关闭'));
    expect(find.text('全部书籍'), findsNothing);
    expect(find.text('新建文件夹'), findsOneWidget);

    await t.longPress(find.byType(Cover).first);
    await t.pumpAndSettle();
    await press(find.text('详情'));
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('设置分组'), findsNothing);
    final viewport = t.getRect(find.byType(ListView).last);
    expect(viewport.top, lessThan(t.getRect(find.text('编辑')).top));
    expect(
      viewport.bottom,
      greaterThan(t.getRect(find.byTooltip('移动到')).bottom),
    );
    expect(find.textContaining('原始文件名'), findsNothing);
    expect(find.text('江上夜航.txt'), findsOneWidget);
    expect(find.text('移动到文件夹'), findsNothing);
    await press(find.byTooltip('移动到'));
    expect(find.text('编辑'), findsOneWidget);
    await press(find.text('新建文件夹').last);
    await press(find.text('根目录').last);
    await t.enterText(find.byType(TextField), '小说');
    await press(find.text('保存'));
    expect(db.books.single.group, '小说');
    expect(find.text('编辑'), findsOneWidget);
    await t.drag(find.byType(ListView).last, const Offset(0, -550));
    await t.pumpAndSettle();
    expect(find.textContaining('所在文件夹　小说'), findsOneWidget);
    await press(find.byType(BackButton));
    await press(find.text('小说'));

    await t.longPress(find.byType(Cover).first);
    await t.pumpAndSettle();
    await press(find.text('详情'));
    await press(find.text('编辑'));
    expect(find.byType(TextFormField), findsNWidgets(3));
    await t.enterText(find.byType(TextFormField).first, '渡口');
    await press(find.text('保存'));
    expect(db.books.single.title, '渡口');
  });
  testWidgets('长短书名封面等高，长按原地多选并清除进度', (t) async {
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
      final longFile = await File(
        '${dir.path}/回到明朝当王爷.txt',
      ).writeAsString('测试长书名');
      await db.add(XFile(longFile.path));
    });
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        localizationsDelegates: readerDelegates,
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

    await press(find.text('书架'));
    final covers = find.byType(Cover);
    expect(covers, findsNWidgets(2));
    final rect = t.getRect(covers.first);
    expect(rect.height, closeTo(t.getSize(covers.last).height, .001));
    expect(rect.width / rect.height, closeTo(.75, .001));
    await t.longPress(covers.first);
    await t.pumpAndSettle();
    expect(t.getRect(covers.first), rect);
    expect(find.text('已选 1 本'), findsOneWidget);
    expect(find.text('详情'), findsOneWidget);
    expect(find.text('未读'), findsNothing);
    expect(find.text('刚开始'), findsNothing);
    await press(find.text('全选'));
    expect(find.text('移出书架'), findsNothing);
    await press(find.text('移除文件'));
    await press(find.text('确认移除'));
    expect(
      db.books.every((b) => b.hidden && b.updated == 0 && b.anchor.isEmpty),
      isTrue,
    );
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
