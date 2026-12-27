import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'epub_doc.dart';
import 'novel.dart';

typedef EpubFlow = ({
  List<Section> sections,
  List<String> links,
  List<List<String>> images,
});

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
      if (rows.first.length > 6 &&
          rows.first[6] == 3 &&
          sections.isNotEmpty &&
          sections.last.end == await text.length())
        return (
          sections: sections,
          images: [for (final r in rows) List<String>.from(r[5])],
          links: [for (final r in rows) r[4] as String],
        );
    } catch (_) {}
  }
  final book = await publication(path);
  final tmp = File('$path.utf8.part');
  final out = await tmp.open(mode: FileMode.write);
  final sections = <Section>[], links = <String>[];
  final images = <List<String>>[], pending = <String>[];
  int size = 0;
  String group = '';
  try {
    await archiveRead(path, (archive) {
      final entries = <String, List<Entry>>{};
      for (final e in book.toc) {
        (entries[e.href.split('#').first] ??= []).add(e);
      }
      final bookHasGroups = book.toc.any((e) => e.group.isNotEmpty);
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
            if (e.href.contains('#')) e.href.split('#').last: e,
        };
        final entry =
            items.where((e) => !e.href.contains('#')).lastOrNull ??
            items.firstOrNull;
        if (entry != null && (entry.group.isNotEmpty || bookHasGroups))
          group = entry.group;
        String title =
            entry?.label ??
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
            final count = illustrationMarker.allMatches(value).length;
            images.add(pending.take(count).toList());
            pending.removeRange(0, count.clamp(0, pending.length));
            size += bytes.length;
          }

          final rows = raw.split('\n');
          final first = rows.first;
          void chapters(int start, String fallback) {
            int lead = start;
            String label = fallback;
            for (int j = start; j < rows.length; j++) {
              if (!isChapterLine(rows[j])) continue;
              if (j > lead) add(label, rows.sublist(lead, j).join('\n'));
              lead = j;
              label = rows[j];
              if (j + 1 < rows.length && splitTitle(rows[j], rows[j + 1], name))
                label += ' ' + rows[j + 1];
            }
            if (lead < rows.length) add(label, rows.sublist(lead).join('\n'));
          }

          if (first.length < 80 && volumeHeading.hasMatch(first)) {
            group = first;
            add(first, first);
            if (raw.length > first.length)
              chapters(1, name == first ? '卷首' : name);
          } else {
            chapters(0, name);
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
            title = label.label;
            if (label.group.isNotEmpty || bookHasGroups) group = label.group;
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
          if (n.localName == 'img' || n.localName == 'svg') {
            final img = n.localName == 'img' ? n : n.querySelector('image');
            final ref =
                img?.attributes.entries
                    .where(
                      (e) => [
                        'src',
                        'href',
                        'xlink:href',
                      ].contains(e.key.toString()),
                    )
                    .firstOrNull
                    ?.value ??
                '';
            String resolved = '';
            try {
              if (ref.isNotEmpty)
                resolved = ref.startsWith('data:image/')
                    ? (ref.length < 16000000 ? ref : '')
                    : target(href, ref).split('#').first;
            } catch (_) {}
            pending.add(resolved);
            buf.writeln('\n$illustrationMarker');
            return;
          }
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
        [s.title, s.start, s.end, s.resource, links[i], images[i], 3],
    ]),
  );
  return (sections: sections, links: links, images: images);
}

// Keep the old UTF-8 marker size so existing offsets and bookmarks still work.
const illustrationMarker = '[插图 · 更多中查看原书]';
Future<Uint8List?> readIllustration((String, String) args) async {
  final (file, ref) = args;
  if (ref.isEmpty) return null;
  if (ref.startsWith('data:image/')) return UriData.parse(ref).contentAsBytes();
  return archiveRead(file, (a) {
    final bytes =
        data(a, ref) ??
        data(
          a,
          a.files
                  .where((f) => f.name.toLowerCase() == ref.toLowerCase())
                  .firstOrNull
                  ?.name ??
              '',
        );
    return bytes == null ? null : Uint8List.fromList(bytes);
  });
}
