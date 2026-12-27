import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/folders.dart';
import '../lib/library.dart';
import '../lib/novel.dart';
import '../lib/reading.dart';
import '../lib/update.dart';

void main() {
  test('同层文件夹拖动后重命名、书籍排序与重启保留顺序', () async {
    final dir = await Directory.systemTemp.createTemp('order');
    addTearDown(() => dir.delete(recursive: true));
    final db = Library(dir);
    await db.load();
    final f = Folders(db)
      ..create('', 'B')
      ..create('B', 'X')
      ..create('', 'C')
      ..create('B', 'Y', color: 2)
      ..create('', 'A')
      ..reorder('B', 'C')
      ..reorder('B${sep}Y', 'B${sep}X')
      ..reorder('B', 'B${sep}Y')
      ..change('B', to: 'D');
    expect(f.children(''), ['C', 'D', 'A']);
    db.prefer('sort', '格式');
    db.close();
    final next = Library(dir);
    await next.load();
    final restored = Folders(next);
    expect(restored.children(''), ['C', 'D', 'A']);
    expect(restored.children('D').map(leaf), ['Y', 'X']);
    expect(restored.colorOf('D${sep}Y'), 2);
    next.close();
  });
  testWidgets('开关菜单十次，正文坐标和高度保持不变', (tester) async {
    const key = ValueKey('body');
    for (int i = 0; i <= 20; i++) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderViewport(
              i.isOdd,
              const Column(
                children: [
                  SizedBox(height: 56),
                  Spacer(),
                  SizedBox(height: 200),
                ],
              ),
              const SizedBox.expand(key: key),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(key)),
        Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio),
      );
    }
  });
  test('两层目录、重命名、解散和重开不改变书籍进度', () async {
    final dir = await Directory.systemTemp.createTemp('folders');
    addTearDown(() => dir.delete(recursive: true));
    final db = Library(dir);
    await db.load();
    final file = await File(
      dir.path + '/note.txt',
    ).writeAsString('第一卷 风\n\n第一章 雨\n正文\n第二卷 夜\n卷内正文\n第二章 云\n');
    final b = await db.add(XFile(file.path));
    await db.mark(b, 'utf8:10');
    final folders = Folders(db)
      ..create('', '小说')
      ..create('小说', '历史', color: 3);
    final p = folders.children('小说').single;
    db.organize([b], group: p);
    expect(() => folders.create(p, '第三层'), throwsFormatException);
    expect(() => folders.change('小说', to: p), throwsFormatException);
    folders.change('小说', to: '长篇');
    expect(parentOf(b.group), '长篇');
    folders.change('长篇');
    expect(b.group, '历史');
    db.close();
    final next = Library(dir);
    await next.load();
    expect(Folders(next).children(''), ['历史']);
    expect(Folders(next).colorOf('历史'), 3);
    expect(next.books.single.anchor, 'utf8:10');
    next.close();
    final toc = await groupIndex((file.path, '', true));
    expect(toc.first.title, '第一卷 风');
    expect(toc[1].title, '第一章 雨');
    expect(toc.first.resource, '第一卷 风');
    expect(toc[2].title, '第二卷 夜');
    expect(volumeOnly(toc[2].title, await readText(file.path, toc[2])), isTrue);
    expect((await readText(file.path, toc[3])).trim(), '卷内正文');
    expect(toc[2].end, toc[3].start);
    expect(await file.exists(), true);
  });
  test('提取中文书名与作者，忽略校对信息', () {
    expect(parseName('《诛仙》（校对版全本）作者：萧鼎'), (name: '诛仙', author: '萧鼎'));
  });
  test('排除同版、降级与非正式版本', () {
    expect(newer('v0.6.10', '0.6.2'), isTrue);
    for (final t in ['v0.6.1', '0.5.0', 'v0.7.0-beta']) {
      expect(newer(t, '0.6.1'), isFalse);
    }
  });
}
