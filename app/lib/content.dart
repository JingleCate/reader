import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

import 'novel.dart';
export 'novel.dart';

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

Future<({String title, String author, String summary})> epubInfo(String path) =>
    withEpub(path, (read) {
      final root = XmlDocument.parse(
        read('META-INF/container.xml'),
      ).findAllElements('rootfile').first.getAttribute('full-path')!;
      final opf = XmlDocument.parse(read(root));
      String field(String name) =>
          opf.descendants
              .whereType<XmlElement>()
              .where((e) => e.name.local == name)
              .firstOrNull
              ?.innerText
              .trim() ??
          '';
      final nodes = opf.descendants.whereType<XmlElement>().toList();
      final roles = <String, String>{
        for (final e in nodes.where(
          (e) => e.name.local == 'meta' && e.getAttribute('property') == 'role',
        ))
          e.getAttribute('refines') ?? '': e.innerText.trim(),
      };
      final authors = <String>{}, unspecified = <String>{};
      for (final e in nodes.where((e) => e.name.local == 'creator')) {
        final role =
            (e.attributes
                        .where((a) => a.name.local == 'role')
                        .firstOrNull
                        ?.value ??
                    roles['#' + (e.getAttribute('id') ?? '')] ??
                    '')
                .toLowerCase()
                .trim();
        final name = e.innerText.trim();
        if (name.isEmpty) continue;
        if (['aut', 'author', '作者'].contains(role)) {
          authors.add(name);
        } else if (role.isEmpty) {
          unspecified.add(name);
        }
      }
      return (
        title: field('title'),
        author: (authors.isEmpty ? unspecified : authors).join('、'),
        summary: html.parseFragment(field('description')).text ?? '',
      );
    });
