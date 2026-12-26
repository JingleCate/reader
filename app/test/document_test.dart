import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/library.dart';
import '../lib/folders.dart';
import '../lib/content.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('版本、署名、书内信息和误匹配', () {
    expect(parseName('《诛仙》（校对版全本）作者：萧鼎'), (name: '诛仙', author: '萧鼎'));
    expect(parseName('《回到明朝当王爷》（精校版全本）'), (name: '回到明朝当王爷', author: ''));
    expect(parseName('《渡口》【完结】知轩藏书下载').author, '');
    expect(parseName('《雪夜》作者：甲（精校版）').author, '甲');
    expect(parseName('雪夜 - 林舟'), (name: '雪夜', author: '林舟'));
    expect(parseName('A-B').author, '');
    expect(identifyBook('下载文件', opening: '知轩藏书\r\n《回到明朝当王爷》\n作 者：月关\n内容简介：'), (
      name: '回到明朝当王爷',
      author: '月关',
    ));
    expect(identifyBook('《夜》作者：旧', creator: '新').author, '新');
    expect(identifyBook('《夜》作者：旧', creator: 'Unknown').author, '旧');
    expect(identifyBook('夜', opening: '第一章 天色\n作者：角色').author, '');
  });
  test('EPUB 优先真实作者，过滤译者并保留共同作者', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final a = Archive()
      ..addFile(
        ArchiveFile.string(
          'META-INF/container.xml',
          '<container><rootfile full-path="book.opf"/></container>',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'book.opf',
          '<package xmlns:dc="urn:d" xmlns:opf="urn:o"><metadata><dc:title>夜</dc:title><dc:creator opf:role="trl">译者</dc:creator><dc:creator id="a">甲</dc:creator><meta refines="#a" property="role">aut</meta><dc:creator opf:role="aut">乙</dc:creator></metadata></package>',
        ),
      );
    final f = File('${root.path}/night.epub');
    await f.writeAsBytes(ZipEncoder().encode(a));
    expect((await epubInfo(f.path)).author, '甲、乙');
  });
  test('批量部分失败、引用重启、共享授权、复制、备份与分类', () async {
    const channel = MethodChannel('qiye/files');
    final root = await Directory.systemTemp.createTemp();
    final bytes = {'a': '作者：甲', 'b': 'second', 'c': '第三本'};
    final released = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'releaseDocument') {
        released.add(call.arguments);
        return true;
      }
      final a = call.arguments;
      if (!bytes.containsKey(a['uri'])) throw PlatformException(code: 'read');
      final value = bytes[a['uri']]!;
      final data = utf8.encode(value);
      if (a['target'] != null) await File(a['target']).writeAsBytes(data);
      return {
        'id': sha256.convert(data).toString(),
        'size': data.length,
        'opening': value,
      };
    });
    Library db = Library(Directory('${root.path}/db'));
    await db.load();
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      db.close();
      await root.delete(recursive: true);
    });
    Map<String, String> row(String uri, String name) => {
      'uri': uri,
      'grant': 'tree',
      'name': name,
    };
    Future<void> meta(Book b, String opening) async {
      b.author = identifyBook(b.title, opening: opening).author;
      db.edit(b);
    }

    final report = await db.importDocuments(
      [
        row('a', 'a.TXT'),
        row('missing', 'broken.txt'),
        row('a', 'duplicate.txt'),
        row('x', 'bad.zip'),
        row('b', 'B.epub'),
        row('c', 'C.pdf'),
      ],
      reference: true,
      metadata: meta,
    );
    expect([report.added, report.existing, report.failures.length], [3, 1, 2]);
    expect(db.books.every((b) => !db.file(b).existsSync()), true);
    final folders = Folders(db)
      ..create('', '文学')
      ..create('文学', '小说');
    db.organize(db.books, group: folders.children('文学').single, category: '待看');
    db.close();
    db = Library(db.dir);
    await db.load();
    final b = db.books.firstWhere((b) => b.title == 'a');
    expect(b.author, '甲');
    expect(b.category, '待看');
    expect(displayPath(b.group), '文学 / 小说');
    await db.prepare(b);
    expect(await db.file(b).readAsString(), '作者：甲');
    await db.clearSession(b);
    final backup = File('${root.path}/backup');
    await db.exportTo(backup);
    expect(db.file(b).existsSync(), false);
    final other = Library(Directory('${root.path}/restore'));
    await other.load();
    try {
      expect(await other.restoreFrom(backup), 3);
      expect(
        other.books.every(
          (e) =>
              other.file(e).existsSync() &&
              other.source(e) == null &&
              e.category == '待看',
        ),
        true,
      );
    } finally {
      other.close();
    }
    bytes['a'] = 'changed';
    await expectLater(db.prepare(b), throwsFormatException);
    expect(await db.file(b).exists(), false);
    bytes['a'] = '作者：甲';
    await db.importDocuments(
      [row('a', 'a.txt')],
      reference: false,
      metadata: meta,
    );
    expect(db.source(b), isNull);
    expect(db.file(b).existsSync(), true);
    expect(released, isEmpty);
    await db.removeCopies(db.books.where((v) => v != b).toList());
    expect(released, ['tree']);
  });
}
