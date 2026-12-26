import '../lib/epub_flow.dart';
import '../lib/novel.dart' show readText;
import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/epub_doc.dart';
import '../lib/pages.dart';
import '../lib/pdf_screen.dart';

void main() {
  test('EPUB 封面声明指向 XHTML 时解析内嵌 SVG 图片', () async {
    final dir = await Directory.systemTemp.createTemp('epub_cover');
    addTearDown(() => dir.delete(recursive: true));
    final zip = Archive();
    void add(String path, String value) {
      zip.addFile(ArchiveFile.bytes(path, utf8.encode(value)));
    }

    add(
      'META-INF/container.xml',
      '<container><rootfile full-path="OPS/book.opf"/></container>',
    );
    add(
      'OPS/book.opf',
      '<package><metadata><meta name="cover" content="a"/></metadata><manifest><item id="a" href="text/title.xhtml"/></manifest><spine><itemref idref="a"/></spine></package>',
    );
    add(
      'OPS/text/title.xhtml',
      '<svg><image xlink:href="../art/001.jpg"/></svg>',
    );
    final bytes = [255, 216, 255, 224, 255, 217];
    zip.addFile(ArchiveFile.bytes('OPS/art/001.jpg', bytes));
    final file = await File(
      dir.path + '/test.epub',
    ).writeAsBytes(ZipEncoder().encode(zip));
    final cached = await File(
      file.path + '.cover',
    ).writeAsString('<html></html>');
    expect(await usableCover(cached.path), false);
    expect(await coverImage(file.path), cached.path);
    expect(await cached.readAsBytes(), bytes);
    expect(await usableCover(cached.path), true);
  });

  testWidgets('分页在不同字号下连续且没有丢字', (tester) async {
    final text = '风过竹林。🌿\n' * 55;
    for (final size in [16.0, 24.0]) {
      final offsets = paginate(
        text,
        TextStyle(fontSize: size, height: 1.5),
        210,
        260,
        TextScaler.noScaling,
      );
      expect(offsets.length, greaterThan(1));
      expect(offsets.first, 0);
      offsets.add(text.length);
      for (var i = 1; i < offsets.length; i++) {
        expect(offsets[i], greaterThan(offsets[i - 1]));
        expect(
          utf8.decode(utf8.encode(text.substring(offsets[i - 1], offsets[i]))),
          text.substring(offsets[i - 1], offsets[i]),
        );
      }
    }
  });
  test('EPUB 图文、样式切换、分级目录、脚注和离线限制', () async {
    final folder = await Directory.systemTemp.createTemp('epub-test');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/book.epub');
    final zip = Archive();
    void add(String name, String value) {
      final b = utf8.encode(value);
      zip.addFile(ArchiveFile(name, b.length, b));
    }

    add(
      'META-INF/container.xml',
      '<container><rootfile full-path="B/book.opf"/></container>',
    );
    add(
      'B/book.opf',
      '<package><manifest><item id="a" href="text/a.xhtml"/><item id="toc" properties="nav" href="menu.xhtml"/><item id="art" properties="cover-image" href="cover.png"/></manifest><spine><itemref idref="a"/></spine></package>',
    );
    add('B/cover.png', 'image');
    add(
      'B/menu.xhtml',
      '<nav epub:type="toc"><ol><li><a href="text/a.xhtml">上卷</a><ol><li><a href="text/a.xhtml#note">注</a></li></ol></li></ol></nav>',
    );
    add('B/style.css', 'p{color:teal}');
    add(
      'B/text/a.xhtml',
      '<link rel="stylesheet" href="../style.css"><h1>第一卷 江南</h1><p onclick="bad()">雨<a href="#note">注</a></p><img src="../cover.png"><aside id="note">小雨</aside><script>bad()</script>',
    );
    await file.writeAsBytes(ZipEncoder().encode(zip));
    final book = await publication(file.path);
    expect(book.cover, 'B/cover.png');
    final flow = await epubFlow(file.path);
    expect(flow.sections.first.title, '第一卷 江南');
    expect(flow.sections.last.title, '注');
    expect(
      await readText(file.path + '.utf8', flow.sections[1]),
      contains('雨注'),
    );
    expect(
      epubOffset(flow, 'B%2Ftext%2Fa.xhtml|0|0|0.5'),
      closeTo(flow.sections.last.end / 2, 1),
    );
    expect((await epubFlow(file.path)).sections, flow.sections);
    expect(book.toc.last.depth, 1);
    expect(book.toc.last.href, target(book.spine.first, '#note'));
    expect(target(book.spine.first, 'https://example.com'), '');
    for (final original in [true, false]) {
      final markup = await chapterHtml(
        file.path,
        book.spine.first,
        original,
        'body{}',
      );
      expect(markup.contains('color:teal'), original);
      expect(markup.contains('data-qiye-volume'), !original);
      expect(markup, contains('data:image/png;base64,'));
      expect(markup, contains('id="note"'));
      expect(markup, isNot(contains('bad()')));
      expect(markup, contains('Content-Security-Policy'));
    }
  });
  test('PDF 裁边对空白页回退并保留正文边距', () {
    final pixels = List.filled(100 * 100 * 4, 255);
    expect(inkBounds(pixels, 100, 100), const Rect.fromLTWH(0, 0, 1, 1));
    for (int i = 20; i < 80; i++) {
      pixels.fillRange((100 * i + 10) * 4, (100 * i + 90) * 4, 0);
    }
    final box = inkBounds(pixels, 100, 100);
    expect(box.left, closeTo(.082, .001));
    expect(box.bottom, closeTo(.818, .001));
  });
  test('PDF 单页放大后平移不越过页面边界', () {
    const box = Rect.fromLTWH(0, 800, 600, 800);
    expect(
      bounded(Offset.zero, box, const Size(300, 400), 2),
      const Offset(75, 900),
    );
    expect(bounded(Offset.zero, box, const Size(600, 1000), 1), box.center);
  });
}
