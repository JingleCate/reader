import 'dart:convert';
import 'dart:io';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'epub_doc.dart';
import 'novel.dart';

typedef EpubFlow = ({List<Section> sections, List<String> links});

int epubOffset(EpubFlow flow, String saved) {
  final parts = saved.split('|');
  final name = Uri.decodeComponent(parts.first);
  final first = flow.links.indexOf(name);
  if (first < 0) return 0;
  final last = flow.links.lastIndexOf(name);
  final from = flow.sections[first].start;
  final length = flow.sections[last].end - from;
  final ratio = parts.length > 1 ? double.tryParse(parts.last) ?? 0 : 0.0;
  return from + (ratio * length).round().clamp(0, length - 1);
}

// Reflow shares TXT byte coordinates. Never rewrite the source EPUB.
Future<EpubFlow> epubFlow(String path) async {
  final text = File('$path.utf8'), index = File('$path.index');
  if (await index.exists() && await text.exists()) {
    try {
      final rows = jsonDecode(await index.readAsString()) as List;
      final sections = <Section>[
        for (final r in rows)
          (
            title: r[0] as String,
            start: r[1] as int,
            end: r[2] as int,
            resource: r[3] as String,
          ),
      ];
      if (sections.isNotEmpty && sections.last.end == await text.length())
        return (
          sections: sections,
          links: [for (final r in rows) r[4] as String],
        );
    } catch (_) {}
  }
  final book = await publication(path);
  final tmp = File('$path.utf8.part');
  final out = await tmp.open(mode: FileMode.write);
  final sections = <Section>[], links = <String>[];
  int size = 0;
  String group = '';
  try {
    await archiveRead(path, (archive) {
      final entries = <String, List<Entry>>{};
      for (final e in book.toc) {
        (entries[e.href.split('#').first] ??= []).add(e);
      }
      for (final href in book.spine) {
        final doc = html.parse(source(archive, href));
        final body = doc.body!;
        for (final e in body.querySelectorAll(
          'script,style,noscript,rt,rp,[hidden]',
        )) {
          e.remove();
        }
        final items = entries[href] ?? [];
        final anchors = {
          for (final e in items)
            if (e.href.contains('#')) e.href.split('#').last: e.label,
        };
        String title =
            items.firstOrNull?.label ??
            body.querySelector('h1,h2,h3')?.text.trim() ??
            doc.querySelector('title')?.text.trim() ??
            '';
        final buf = StringBuffer();
        void newline() {
          if (buf.isNotEmpty) buf.writeln();
        }

        void emit() {
          final raw = buf
              .toString()
              .split('\n')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .join('\n');
          buf.clear();
          if (raw.isEmpty) return;
          final name = title.isEmpty
              ? '第 ' + (sections.length + 1).toString() + ' 节'
              : title;
          void add(String label, String value) {
            final bytes = utf8.encode('$value\n');
            if (size + bytes.length > 256 * 1024 * 1024)
              throw const FormatException('书籍过大');
            out.writeFromSync(bytes);
            sections.add((
              title: label,
              start: size,
              end: size + bytes.length,
              resource: group,
            ));
            links.add(href);
            size += bytes.length;
          }

          final first = raw.split('\n').first;
          if (first.length < 80 && volumeHeading.hasMatch(first)) {
            group = first;
            add(first, first);
            if (raw.length > first.length)
              add(name == first ? '卷首' : name, raw.substring(first.length + 1));
          } else {
            add(name, raw);
          }
        }

        void visit(Node n) {
          if (n is Text) {
            buf.write(n.data.replaceAll(RegExp(r'[\t\n\r ]+'), ' '));
            return;
          }
          if (n is! Element) return;
          final label = anchors[n.id] ?? anchors[n.attributes['name']];
          if (label != null) {
            emit();
            title = label;
          }
          final block = const {
            'p',
            'div',
            'section',
            'article',
            'br',
            'h1',
            'h2',
            'h3',
            'h4',
            'h5',
            'h6',
            'li',
            'tr',
            'blockquote',
            'pre',
            'hr',
          }.contains(n.localName);
          if (block) newline();
          if (n.localName == 'img' || n.localName == 'svg')
            buf.writeln('\n[插图 · 更多中查看原书]');
          for (final child in n.nodes) {
            visit(child);
          }
          if (block) newline();
        }

        visit(body);
        emit();
      }
    });
  } finally {
    await out.close();
  }
  if (sections.isEmpty) throw const FormatException('没有可重排正文');
  await tmp.rename(text.path);
  await index.writeAsString(
    jsonEncode([
      for (final (i, s) in sections.indexed)
        [s.title, s.start, s.end, s.resource, links[i]],
    ]),
  );
  return (sections: sections, links: links);
}
