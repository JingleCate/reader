import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/library.dart';

void main() {
  test(
    'folder import, shelf metadata and removal never alter original',
    () async {
      final root = await Directory.systemTemp.createTemp('shelf');
      addTearDown(() => root.delete(recursive: true));
      final src = File('${root.path}/selection.part');
      await src.writeAsString('夜雨');
      final db = Library(Directory('${root.path}/books'));
      await db.load();
      expect(db.importMode, '复制到应用内');
      db.prefer('storage', '引用原文件');
      final b = await db.add(XFile(src.path), nameOverride: '夜雨.TXT');
      b.author = '作者';
      db.edit(b);
      db.organize([b], group: '短篇');
      await db.mark(b, 'byte:0|0.4');
      b.progress = 40;
      db.organize([b], category: '散文');
      expect(b.anchor, 'byte:0|0.4');
      db.prefer('chapter:' + b.id, '旧章节');
      db.prefer('pdf:' + b.id, '12');
      db.organize([b], hide: true);
      expect(b.anchor, isEmpty);
      expect(b.progress, 0);
      expect(b.updated, 0);
      expect(await db.file(b).exists(), isTrue);
      db.close();
      final after = Library(db.dir);
      await after.load();
      expect(after.importMode, '引用原文件');
      final row = after.books.single;
      expect(row.hidden, isTrue);
      expect(row.group, '短篇');
      expect(row.author, '作者');
      expect(row.anchor, isEmpty);
      expect(row.updated, 0);
      expect(row.progress, 0);
      expect(after.pref('chapter:' + row.id, ''), isEmpty);
      expect(after.pref('pdf:' + row.id, ''), isEmpty);
      after.organize([row]);
      await after.mark(row, 'byte:0|0.5');
      await after.removeCopies([row]);
      expect(await after.file(row).exists(), isFalse);
      expect(await src.readAsString(), '夜雨');
      final again = await after.add(XFile(src.path), nameOverride: '重命名.txt');
      expect(again.hidden, isFalse);
      expect(again.anchor, isEmpty);
      expect(after.books.length, 1);
      after.close();
    },
  );
}
