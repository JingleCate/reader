import 'dart:io';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:archive/archive.dart';

import '../lib/content.dart';
import '../lib/library.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('shelf');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
  test(
    'TXT offsets, deduplication and reading position survive restart',
    () async {
      final src = File(dir.path + '/sample.txt');
      await src.writeAsString('第一章 出发\r\n海岸。\r\n第二章 夜色\n星光。');
      final db = Library(Directory(dir.path + '/shelf'));
      await db.load();
      final b = await db.add(XFile(src.path));
      expect(await db.file(b).readAsBytes(), await src.readAsBytes());
      await db.add(XFile(src.path));
      expect(db.books.length, 1);
      final toc = await indexText(db.file(b).path);
      expect(toc.length, 2);
      expect(await readText(db.file(b).path, toc.last), '第二章 夜色\n星光。');
      await db.mark(b, 'byte:0|0.5');
      db.close();
      final restored = Library(db.dir);
      await restored.load();
      expect(restored.books.single.anchor, b.anchor);
      expect(restored.device, db.device);
      restored.close();
      expect(await src.exists(), isTrue);
    },
  );
  test('EPUB reads spine order and skips scripts', () async {
    final zip = Archive();
    void add(String name, String text) {
      final bytes = utf8.encode(text);
      zip.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    add(
      'META-INF/container.xml',
      '<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>',
    );
    add(
      'OPS/book.opf',
      '<package><manifest><item id="a" href="a.xhtml"/><item id="b" href="b.xhtml"/></manifest><spine><itemref idref="b"/><itemref idref="a"/></spine></package>',
    );
    add('OPS/a.xhtml', '<p>第二节</p>');
    add('OPS/b.xhtml', '<p>第一节</p><script>ignored</script>');
    final f = File(dir.path + '/sample.epub');
    await f.writeAsBytes(ZipEncoder().encode(zip));
    final toc = await indexEpub(f.path);
    expect(await readEpub(f.path, toc.first), '第一节');
    expect(await readEpub(f.path, toc.last), '第二节');
  });
}
