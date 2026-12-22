import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

typedef Section = ({String title, int start, int end, String resource});

/// UTF-8 source offsets remain stable when the page width changes.
Future<List<Section>> indexText(String path) async {
  final starts = <(String, int)>[];
  final heading = RegExp(r'^第[0-9零一二三四五六七八九十百千万两〇]+[章节卷回部篇].{0,70}$');
  int pos = 0, line = 0, block = 0;
  final prefix = <int>[];
  void finish() {
    if (prefix.length <= 300) {
      final text = utf8.decode(prefix).trim();
      if (heading.hasMatch(text)) {
        if (starts.isEmpty && line > 0) starts.add(('开篇', 0));
        starts.add((text, line));
        block = line;
      }
    }
    prefix.clear();
    line = pos;
  }

  await for (final data in File(path).openRead()) {
    for (final b in data) {
      if (pos - block >= 128 * 1024 && (b & 192) != 128 && b != 10) {
        if (starts.isEmpty) starts.add(('正文', 0));
        starts.add(('正文 · 续读', pos));
        block = pos;
      }
      pos++;
      if (b == 10) {
        finish();
      } else if (prefix.length <= 300) {
        prefix.add(b);
      }
    }
  }
  if (pos == 0) throw const FormatException('文件为空');
  if (line < pos) finish();
  if (starts.isEmpty) starts.add(('正文', 0));
  return [
    for (int i = 0; i < starts.length; i++)
      (
        title: starts[i].$1,
        start: starts[i].$2,
        end: i + 1 < starts.length ? starts[i + 1].$2 : pos,
        resource: '',
      ),
  ];
}

Future<String> readText(String path, Section s) =>
    File(path).openRead(s.start, s.end).transform(utf8.decoder).join();

/// Local text-only EPUB fallback. Never extract arbitrary archive paths to disk.
Future<T> withEpub<T>(
  String path,
  T Function(String Function(String)) run,
) async {
  final input = InputFileStream(path);
  try {
    final zip = ZipDecoder().decodeStream(input);
    String read(String name) {
      final entry = zip.findFile(name);
      if (entry == null || !entry.isFile || entry.size > 12 * 1024 * 1024) {
        throw const FormatException('章节缺失或超过大小限制');
      }
      return utf8.decode(entry.content);
    }

    return run(read);
  } finally {
    await input.close();
  }
}

Future<List<Section>> indexEpub(String path) => withEpub(path, (read) {
  final container = XmlDocument.parse(read('META-INF/container.xml'));
  final root = container
      .findAllElements('rootfile')
      .first
      .getAttribute('full-path')!;
  final opf = XmlDocument.parse(read(root));
  final entries = {
    for (final item in opf.findAllElements('item'))
      item.getAttribute('id'): item.getAttribute('href'),
  };
  final sections = <Section>[];
  for (final item in opf.findAllElements('itemref')) {
    final href = entries[item.getAttribute('idref')];
    if (href == null) continue;
    final resource = Uri.decodeComponent(Uri(path: root).resolve(href).path);
    sections.add((
      title: '第 ${sections.length + 1} 节',
      start: 0,
      end: 0,
      resource: resource,
    ));
  }
  if (sections.isEmpty) throw const FormatException('找不到 EPUB 阅读顺序');
  return sections;
});

Future<String> readEpub(String path, Section s) => withEpub(path, (read) {
  final doc = html.parse(read(s.resource));
  for (final e in doc.querySelectorAll('script,style,noscript')) {
    e.remove();
  }
  for (final e in doc.querySelectorAll('br,p,h1,h2,h3,h4,li,div,blockquote')) {
    e.nodes.add(dom.Text('\n'));
  }
  final body = doc.body?.text.trim() ?? '';
  return body.isEmpty ? '本节没有可显示的文字，可能是插图页。' : body;
});
