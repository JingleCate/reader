import 'novel.dart' show volumeHeading;
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

typedef Entry = ({String label, String href, int depth, String group});
typedef EpubIndex = ({List<String> spine, List<Entry> toc, String cover});

String target(String base, String href) {
  final u = Uri(path: base).resolve(href);
  if (u.hasScheme || u.hasAuthority) return '';
  return Uri.decodeComponent(u.path) +
      (u.hasFragment ? '#' + Uri.decodeComponent(u.fragment) : '');
}

Future<T> archiveRead<T>(String file, T Function(Archive) action) async {
  final stream = InputFileStream(file);
  try {
    return action(ZipDecoder().decodeStream(stream));
  } finally {
    await stream.close();
  }
}

List<int>? data(Archive a, String name) {
  final e = a.findFile(name);
  return e != null && e.isFile && e.size <= 12 * 1024 * 1024 ? e.content : null;
}

String source(Archive a, String name) =>
    utf8.decode(data(a, name) ?? (throw const FormatException('文件缺失或过大')));

Future<EpubIndex> publication(String file) => archiveRead(file, (a) {
  final opf = XmlDocument.parse(
    source(a, 'META-INF/container.xml'),
  ).findAllElements('rootfile').first.getAttribute('full-path')!;
  final doc = XmlDocument.parse(source(a, opf));
  final items = <String, String>{};
  String nav = '', ncx = '', cover = '';
  for (final e in doc.findAllElements('item')) {
    final id = e.getAttribute('id')!,
        path = target(opf, e.getAttribute('href')!);
    items[id] = path;
    final props = (e.getAttribute('properties') ?? '').split(' ');
    if (props.contains('nav')) nav = path;
    if (props.contains('cover-image')) cover = path;
    if (e.getAttribute('media-type') == 'application/x-dtbncx+xml') ncx = path;
  }
  for (final e in doc.findAllElements('meta')) {
    if (e.getAttribute('name') == 'cover' && cover.isEmpty)
      cover = items[e.getAttribute('content')] ?? '';
  }
  final spine = [
    for (final e in doc.findAllElements('itemref'))
      ?items[e.getAttribute('idref')],
  ]..remove('');
  if (spine.isEmpty) throw const FormatException('目录为空');
  final toc = <Entry>[];
  if (nav.isNotEmpty) {
    try {
      final nodes = html.parse(source(a, nav)).querySelectorAll('nav');
      final list =
          nodes
              .where(
                (e) =>
                    e.attributes['epub:type'] == 'toc' ||
                    e.attributes['role'] == 'doc-toc',
              )
              .firstOrNull ??
          nodes.first;
      for (final link in list.querySelectorAll('a[href]')) {
        var depth = 0;
        String group = '';
        final own = link.parent?.localName == 'li' ? link.parent : null;
        if (own != null &&
            own.children.any((e) => e.localName == 'ol' || e.localName == 'ul'))
          group = link.text.trim();
        for (var p = link.parent; p != null && p != list; p = p.parent) {
          if (p.localName == 'li') {
            depth++;
            if (depth > 1 && group.isEmpty)
              group =
                  p.children
                      .where((e) => e.localName == 'a' || e.localName == 'span')
                      .firstOrNull
                      ?.text
                      .trim() ??
                  '';
          }
        }
        final path = target(nav, link.attributes['href']!);
        if (path.isNotEmpty)
          toc.add((
            label: link.text.trim(),
            href: path,
            group: group,
            depth: depth > 0 ? depth - 1 : 0,
          ));
      }
    } catch (_) {}
  }
  if (toc.isEmpty && ncx.isNotEmpty) {
    try {
      void visit(XmlElement node, int level, [String parent = '']) {
        for (final point in node.findElements('navPoint')) {
          final name = point.getElement('navLabel')?.innerText.trim() ?? '';
          final group = point.findElements('navPoint').isNotEmpty
              ? name
              : parent;
          final href = point.getElement('content')?.getAttribute('src');
          if (href != null)
            toc.add((
              label: name,
              group: group,
              href: target(ncx, href),
              depth: level,
            ));
          visit(point, level + 1, group);
        }
      }

      visit(
        XmlDocument.parse(source(a, ncx)).findAllElements('navMap').first,
        0,
      );
    } catch (_) {}
  }
  if (toc.isEmpty)
    for (var i = 0; i < spine.length; i++) {
      toc.add((
        label: '第 ' + (i + 1).toString() + ' 节',
        href: spine[i],
        depth: 0,
        group: '',
      ));
    }
  String flat = '';
  for (int i = 0; i < toc.length; i++) {
    final e = toc[i];
    if (e.group.isNotEmpty) {
      flat = '';
      continue;
    }
    if (volumeHeading.hasMatch(e.label) || RegExp(r'^[上中下]卷').hasMatch(e.label))
      flat = e.label;
    if (flat.isNotEmpty)
      toc[i] = (label: e.label, href: e.href, depth: e.depth, group: flat);
  }
  return (spine: spine, toc: toc, cover: cover);
});

// Older imports sometimes cached the XHTML cover document as an image.
Future<bool> usableCover(String path) async {
  if (path.isEmpty) return false;
  try {
    final bytes = await File(
      path,
    ).openRead(0, 128).fold<List<int>>([], (out, part) => out..addAll(part));
    if (bytes.length < 4) return false;
    return !utf8.decode(bytes, allowMalformed: true).trimLeft().startsWith('<');
  } on FileSystemException {
    return false;
  }
}

Future<String> coverImage(String path) async {
  final book = await publication(path);
  final bytes = await archiveRead(path, (a) {
    final raster = RegExp(
      r'\.(jpe?g|png|webp|gif|bmp|avif)$',
      caseSensitive: false,
    );
    final coverName = RegExp(
      r'(^|[/_-])(cover|front|fengmian|封面)([-_0-9.]|$)',
      caseSensitive: false,
    );
    final names = {
      for (final f in a.files)
        if (f.isFile) f.name.toLowerCase(): f.name,
    };
    final candidates = <String>{};
    void add(String href) {
      final resolved = names[href.split('#').first.toLowerCase()];
      if (resolved != null) candidates.add(resolved);
    }

    add(book.cover);
    for (final name in names.values.where(coverName.hasMatch)) {
      if (raster.hasMatch(name)) add(name);
    }
    for (final page in {
      book.cover,
      ...book.spine.take(1),
      ...names.values.where(coverName.hasMatch),
    }) {
      if (!RegExp(
        r'\.(x?html?|svg)(#.*)?$',
        caseSensitive: false,
      ).hasMatch(page))
        continue;
      try {
        final doc = html.parse(source(a, page.split('#').first));
        for (final img in doc.querySelectorAll('img,image')) {
          final src =
              img.attributes['src'] ??
              img.attributes['href'] ??
              img.attributes.entries
                  .where((e) => e.key.toString().endsWith('href'))
                  .firstOrNull
                  ?.value;
          if (src != null) add(target(page, src));
        }
      } catch (_) {}
    }
    for (final name in candidates) {
      final b = data(a, name);
      if (b != null &&
          b.length >= 4 &&
          ((b[0] == 255 && b[1] == 216) ||
              (b[0] == 137 && b[1] == 80) ||
              (b[0] == 71 && b[1] == 73) ||
              (b[0] == 82 && b[1] == 73) ||
              (b[0] == 66 && b[1] == 77) ||
              (b.length > 11 &&
                  ascii.decode(b.sublist(4, 8), allowInvalid: true) == 'ftyp')))
        return b;
    }
    return null;
  });
  if (bytes == null) return '';
  return (await File('$path.cover').writeAsBytes(bytes)).path;
}

Future<String> chapterHtml(
  String file,
  String path,
  bool original,
  String css,
) => archiveRead(file, (a) {
  final doc = html.parse(source(a, path));
  var budget = 32 * 1024 * 1024;
  String embed(String base, String ref) {
    if (ref.startsWith('data:image/')) return ref;
    final key = target(base, ref);
    final type = const {
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'png': 'image/png',
      'gif': 'image/gif',
      'webp': 'image/webp',
      'svg': 'image/svg+xml',
      'woff': 'font/woff',
      'woff2': 'font/woff2',
      'ttf': 'font/ttf',
      'otf': 'font/otf',
    }[key.split('.').last.toLowerCase()];
    if (type == null || budget <= 0) return '';
    final bytes = data(a, key);
    if (bytes == null || (budget -= bytes.length) < 0) return '';
    return 'data:$type;base64,' + base64Encode(bytes);
  }

  final rules = StringBuffer();
  if (original) {
    for (final e in doc.querySelectorAll('link[rel=stylesheet],style')) {
      final key = e.localName == 'link'
          ? target(path, e.attributes['href'] ?? '')
          : path;
      final style = e.localName == 'link'
          ? utf8.decode(data(a, key) ?? [], allowMalformed: true)
          : e.text;
      rules.writeln(
        style.replaceAllMapped(
          RegExp(r'''url\(\s*["']?([^"')]+)["']?\s*\)'''),
          (m) => 'url("' + embed(key, m[1]!.trim()) + '")',
        ),
      );
    }
  }
  for (final e in doc.querySelectorAll(
    'script,style,noscript,link,meta,base,iframe,object,embed,form,video,audio,source',
  )) {
    e.remove();
  }
  for (final e in doc.querySelectorAll('*')) {
    e.attributes.removeWhere(
      (k, v) =>
          k.toString().toLowerCase().startsWith('on') ||
          k == 'srcset' ||
          (!original && k == 'style'),
    );
    if (e.localName == 'img' || e.localName == 'image') {
      final src =
          e.attributes['src'] ??
          e.attributes['href'] ??
          e.attributes.entries
              .where((x) => x.key.toString() == 'xlink:href')
              .firstOrNull
              ?.value ??
          '';
      final url = embed(path, src);
      if (e.localName == 'img') {
        e.attributes['src'] = url;
      } else {
        e.attributes['href'] = url;
        e.attributes.removeWhere((k, v) => k.toString() == 'xlink:href');
      }
    }
  }
  if (!original) {
    final first = doc.body?.querySelector('h1,h2,h3,h4,p');
    final text = first?.text.trim() ?? '';
    if (first != null &&
        text.length <= 70 &&
        volumeHeading.hasMatch(text) &&
        doc.body!.text.trimLeft().startsWith(text) &&
        first.querySelector('img,svg') == null) {
      first.attributes['data-qiye-volume'] = 'true';
    }
  }
  doc.head!.innerHtml =
      '''<meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; font-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"><meta name="viewport" content="width=device-width, initial-scale=1">''';
  doc.head!.append(
    html.parseFragment('<style></style>').children.first
      ..text = '$rules\n$css'.replaceAll('<', r'\3c '),
  );
  return '<!doctype html>' + doc.documentElement!.outerHtml;
});
