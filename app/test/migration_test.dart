import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/library.dart';
import '../lib/reader_sync.dart';

void main() {
  late Directory dir;
  late File catalog;
  late Book first, second;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('qiye');
    catalog = File('${dir.path}/catalog.json');
    first = Book('a' * 64, '归途', BookFormat.txt, 42);
    first.history.save('local', 'byte:40|0.7');
    second = Book('b' * 64, '长夜', BookFormat.pdf, 0);
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
  Future<void> seed(List<Book> books) async {
    await catalog.writeAsString(
      jsonEncode({
        'device': 'local',
        'books': books.map((b) => b.encode()).toList(),
      }),
    );
  }

  test(
    'migration preserves order, progress, device and original JSON exactly once',
    () async {
      await seed([first, second]);
      final original = await catalog.readAsString();
      final db = Library(dir);
      await db.load();
      expect(db.device, 'local');
      expect(db.books.map((b) => b.title), ['归途', '长夜']);
      expect(db.books.first.anchor, first.anchor);
      await db.mark(db.books.last, '6');
      db.close();
      expect(await catalog.readAsString(), original);
      final next = Library(dir);
      await next.load();
      expect(next.books.length, 2);
      expect(next.books.first.anchor, '6');
      expect(next.books.last.anchor, first.anchor);
      next.close();
    },
  );
  test('a bad row rolls back prior inserts and allows retry', () async {
    await seed([Book('bad', '损坏', BookFormat.txt, 0), second]);
    await expectLater(Library(dir).load(), throwsFormatException);
    expect(await catalog.exists(), isTrue);
    await seed([second]);
    final db = Library(dir);
    await db.load();
    expect(db.books.single.title, '长夜');
    db.close();
  });
}
