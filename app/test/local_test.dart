import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../lib/typeset.dart';
import '../lib/journal.dart';
import '../lib/library.dart';

class ManualWatch implements Stopwatch {
  @override
  bool isRunning = false;
  @override
  int elapsedMilliseconds = 0;
  @override
  void reset() => elapsedMilliseconds = 0;
  @override
  void start() => isRunning = true;
  @override
  void stop() => isRunning = false;
  void tick(int ms) {
    if (isRunning) elapsedMilliseconds += ms;
  }

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

void main() {
  test('切后台与重复暂停不重复计时', () async {
    final dir = await Directory.systemTemp.createTemp('clock');
    final db = Library(dir);
    await db.load();
    addTearDown(() {
      db.close();
      dir.deleteSync(recursive: true);
    });
    final b = await db.add(
      XFile((await File('${dir.path}/test.txt').writeAsString('示例')).path),
    );
    final watch = ManualWatch();
    final clock = ReadingClock(db, b, watch: watch);
    clock.active(true);
    watch.tick(15000);
    clock.checkpoint();
    clock.active(true);
    watch.tick(5000);
    clock.active(false);
    clock.active(false);
    watch.tick(60000);
    clock.active(true);
    watch.tick(2000);
    clock.active(false);
    expect(db.times(b).values.reduce((a, b) => a + b), 22000);
  });

  test('清理开篇广告与调整段落不改变原文锚点', () {
    const raw =
        '============\n更多精校小说尽在知轩藏书下载：\nhttps://zxcs.zip/\n\n《渡口》\n作者：甲\n  天色🌙已晚。\n\n那时有人说：https://example.org\n';
    final orig = DisplayText(raw, clean: false, indent: false, gap: false);
    expect(orig.text, raw);
    for (final gap in [true, false]) {
      final doc = DisplayText(raw, clean: true, indent: true, gap: gap);
      expect(doc.text, startsWith('《渡口》'));
      expect(doc.text, contains('　　天色🌙已晚。'));
      expect(doc.text, contains('https://example.org'));
      for (final word in ['作者', '天色', '已晚', '那时', 'example']) {
        final offset = utf8.encode(raw.substring(0, raw.indexOf(word))).length;
        expect(doc.position(offset), doc.text.indexOf(word));
        expect(doc.byte(doc.position(offset)), offset);
      }
    }
  });
  test('朗读分句不切开代理对', () {
    final text = '雨' * 219 + '🌙' + '风' * 600;
    final parts = speechChunks(text).toList();
    expect(parts.join(), text);
    for (final p in parts) {
      expect(utf8.decode(utf8.encode(p)), p);
    }
  });
  test('空库恢复书籍、笔记、进度、封面、设置与跨日统计，重复恢复不覆盖', () async {
    final root = await Directory.systemTemp.createTemp('qiye-recover');
    addTearDown(() => root.delete(recursive: true));
    final source = Library(Directory('${root.path}/a'));
    await source.load();
    final file = await File('${root.path}/小说.txt').writeAsString('第一章\n渡口');
    final b = await source.add(XFile(file.path));
    b.cover = '${source.file(b).path}.cover';
    await File(b.cover).writeAsBytes([1, 2, 3]);
    b.group = '小说';
    source.edit(b);
    await source.mark(b, 'utf8:10');
    source.prefer('indent', '1');
    source.writeNotes(b, [
      {'note': '夜航', 'label': '第一章', 'anchor': b.anchor},
    ]);
    source.logTime(b, DateTime(2026, 12, 23, 0, 0, 12), 30000);
    final archive = File('${root.path}/test.qiye');
    await source.exportTo(archive);
    source.close();
    await source.dir.delete(recursive: true);
    final db = Library(Directory('${root.path}/b'));
    await db.load();
    final bad = await archive.copy('${root.path}/bad.qiye');
    final bytes = await bad.readAsBytes();
    bytes.last ^= 1;
    await bad.writeAsBytes(bytes);
    await expectLater(db.restoreFrom(bad), throwsFormatException);
    expect(db.books, isEmpty);
    expect(await db.file(b).exists(), isFalse);
    expect(await db.restoreFrom(archive), 1);
    db.close();
    final reload = Library(db.dir);
    await reload.load();
    addTearDown(reload.close);
    final x = reload.books.single;
    expect(x.anchor, 'utf8:10');
    expect(x.group, '小说');
    expect(await File(x.cover).readAsBytes(), [1, 2, 3]);
    expect(await reload.file(x).readAsString(), '第一章\n渡口');
    expect(reload.notes(x).single['note'], '夜航');
    expect(reload.times(x), {'2026-12-22': 18000, '2026-12-23': 12000});
    expect(reload.pref('indent', '0'), '1');
    await reload.mark(x, 'utf8:15');
    expect(await reload.restoreFrom(archive), 0);
    expect(x.anchor, 'utf8:15');
    expect(reload.notes(x).length, 1);
  });
  testWidgets('离线朗读定时停止并清理通道', (t) async {
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(localChannel, (MethodCall c) async {
      calls.add(c.method);
      if (c.method == 'speak') {
        await Future<void>.delayed(const Duration(minutes: 6));
        return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(localChannel, null));
    await t.pumpWidget(
      MaterialApp(home: Scaffold(body: SpeechPanel((i) async => '测试'))),
    );
    await t.tap(find.text('5 分钟'));
    await t.pump();
    await t.tap(find.text('开始朗读'));
    await t.pump();
    await t.pump(const Duration(minutes: 5));
    expect(calls, ['speak', 'stop']);
    expect(find.text('已定时停止'), findsOneWidget);
    await t.pump(const Duration(minutes: 1));
    expect(calls, ['speak', 'stop']);
  });
}
