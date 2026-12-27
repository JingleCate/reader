import 'dart:convert';

import 'library.dart';

const sep = '\u001f';
String parentOf(String p) => p.contains(sep) ? p.split(sep).first : '';
String leaf(String path) => path.split(sep).last;
String displayPath(String path) =>
    path.isEmpty ? '根目录' : path.replaceAll(sep, ' / ');
bool inside(String path, String root) =>
    path == root || path.startsWith('$root$sep');

class Folders {
  final Library db;
  late Set<String> paths;
  late Map<String, int> colors;
  int colorOf(String p) => (colors[p] ?? 0).clamp(0, 5);
  Folders(this.db) {
    colors = Map<String, int>.from(jsonDecode(db.pref('folderColors', '{}')));
    paths = {
      ...List<String>.from(jsonDecode(db.pref('folders', '[]'))),
      for (final b in db.books)
        if (b.group.isNotEmpty) b.group,
    };
    paths.addAll(paths.map(parentOf).where((p) => p.isNotEmpty).toList());
  }
  List<String> children(String root) =>
      paths.where((p) => parentOf(p) == root).toList();

  void reorder(String from, String target) {
    final root = parentOf(from);
    if (from == target ||
        root != parentOf(target) ||
        !paths.contains(from) ||
        !paths.contains(target))
      return;
    final siblings = children(root);
    final index = siblings.indexOf(target);
    siblings.remove(from);
    siblings.insert(index, from);
    var i = 0;
    commit(
      {for (final p in paths) parentOf(p) == root ? siblings[i++] : p},
      {},
      colors,
    );
  }

  String pathFor(String root, String name) {
    if (root.isNotEmpty && (!paths.contains(root) || root.contains(sep)))
      throw const FormatException('子文件夹内不能再建文件夹');
    if (name.trim().isEmpty || name.contains(sep) || name.contains('/'))
      throw const FormatException('请填写有效名称');
    return root.isEmpty ? name.trim() : root + sep + name.trim();
  }

  void create(String root, String name, {int color = 0}) {
    final p = pathFor(root, name);
    if (paths.contains(p)) throw const FormatException('已有同名文件夹');
    commit({...paths, p}, {}, {...colors, p: color});
  }

  void change(String from, {String? to, int? color}) {
    if (!paths.contains(from)) return;
    if (from == to) {
      if (color != null) commit(paths, {}, {...colors, from: color});
      return;
    }
    final mapping = <String, String>{from: to ?? parentOf(from)};
    if (to != null &&
        (inside(to, from) || pathFor(parentOf(to), leaf(to)) != to))
      throw const FormatException('不能移入自身或子目录');
    for (final child in children(from)) {
      if (to != null && to.contains(sep))
        throw const FormatException('移动后会超过根目录下两层限制');
      mapping[child] = to == null ? leaf(child) : to + sep + leaf(child);
    }
    final next = paths.difference(mapping.keys.toSet());
    for (final e in mapping.entries) {
      if (e.key == from && to == null) continue;
      if (!next.add(e.value)) throw const FormatException('目标位置已有同名文件夹');
    }
    final updated = {...colors}..removeWhere((k, v) => mapping.containsKey(k));
    for (final e in mapping.entries) {
      if (e.key == from && to == null) continue;
      updated[e.value] = e.key == from && color != null
          ? color
          : colorOf(e.key);
    }
    if (to != null && parentOf(to) == parentOf(from)) {
      // Preserve sibling positions on rename, including nested folders.
      commit({for (final p in paths) mapping[p] ?? p}, mapping, updated);
    } else {
      commit(next, mapping, updated);
    }
  }

  void commit(
    Set<String> next,
    Map<String, String> mapping,
    Map<String, int> updated,
  ) {
    db.saveFolders(next, {
      for (final b in db.books)
        if (mapping.containsKey(b.group)) b: mapping[b.group]!,
    }, updated);
    colors = updated;
    paths = next;
  }
}

// Strip edition/download labels only. Parentheses can be part of a title.
// Strip edition/download labels only. Parentheses can be part of a title.
final _edition = RegExp(
  r'[\[【（(](?:[^\]】）)\n]{0,28}(?:精校|校对|校訂|校訂版|全本|全集|完本|完结|完整版|修订版|无删减|番外|插图版|电子版|TXT|EPUB|PDF|知轩藏书|下载|www\.|\.com|\.zip)[^\]】）)\n]{0,24})[\]】）)]',
  caseSensitive: false,
);
final _by = RegExp(
  r'^(?:作\s*者|著者|原著|作家|文\s*[/／]|by\b)\s*[:：=]?\s*',
  caseSensitive: false,
);
String _strip(String s) => s
    .replaceAll('\uFEFF', '')
    .replaceAll(_edition, ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
String cleanAuthor(String value) {
  var s = _strip(
    value,
  ).replaceFirst(_by, '').replaceFirst(RegExp(r'^[\s_\-—：:]+'), '').trim();
  s = s
      .split(
        RegExp(
          r'\s*(?:https?://|www\.|[|｜]|(?:内容)?简介[:：]|译者[:：]|校对[:：]|[（(]译者)',
          caseSensitive: false,
        ),
      )
      .first
      .trim();
  s = s.replaceFirst(RegExp(r'\s*(?:所著|著|作品)$'), '').trim();
  if (s.length > 64 ||
      RegExp(
        r'^(?:未知(?:作者)?|佚名作者|unknown(?: author)?|anonymous|作者|精校版|全本|全集|完本|完结|校对版|无|null)$|下载|藏书|小说网|https?://|[<>《》：:=]|^\d+$',
        caseSensitive: false,
      ).hasMatch(s))
    return '';
  return s;
}

({String name, String author}) parseName(String value) {
  final s = _strip(value);
  final bracket = RegExp(r'《([^》]+)》').firstMatch(s);
  if (bracket != null) {
    final before = s.substring(0, bracket.start).trim(),
        after = s.substring(bracket.end).trim();
    final raw = after.isNotEmpty
        ? after
        : (_by.hasMatch(before) || before.endsWith('著') ? before : '');
    final author = cleanAuthor(raw);
    return (
      name: bracket[1]!.trim(),
      author:
          _by.hasMatch(raw) ||
              RegExp(r'^[\u3400-\u9fff·a-zA-Z0-9]{1,12}$').hasMatch(author)
          ? author
          : '',
    );
  }
  final pair =
      RegExp(
        r'^(.+?)(?:[\s_\-—]*作\s*者\s*[:：=]\s*|\s+by\s+|[\s_]+作者\s+)(.+)$',
        caseSensitive: false,
      ).firstMatch(s) ??
      RegExp(r'^(.+)\s+-\s+(.+)$').firstMatch(s);
  if (pair != null)
    return (name: pair[1]!.trim(), author: cleanAuthor(pair[2]!));
  return (name: s.isEmpty ? value : s, author: '');
}

({String name, String author}) identifyBook(
  String filename, {
  String opening = '',
  String title = '',
  String creator = '',
}) {
  final file = parseName(filename);
  var name = title.trim().isEmpty ? '' : parseName(title).name;
  var author = cleanAuthor(creator);
  if (author.isEmpty && title.contains('作者')) author = parseName(title).author;
  for (final line in opening.split(RegExp(r'[\r\n]+')).take(60)) {
    final s = _strip(line);
    if (RegExp(r'^(?:内容简介|简介|正文|第.{1,10}[章卷回节])').hasMatch(s)) break;
    if (s.length > 100 || s.isEmpty) continue;
    final labeled = RegExp(r'^书\s*名\s*[:：]\s*(.+)$').firstMatch(s);
    if (labeled != null ||
        RegExp(
          r'^《[^》]+》(?:\s*(?:作者|著者|by\b).*)?$',
          caseSensitive: false,
        ).hasMatch(s)) {
      final found = parseName(labeled?[1] ?? s);
      if (name.isEmpty) name = found.name;
      if (author.isEmpty) author = found.author;
    } else if (author.isEmpty &&
        RegExp(r'^(?:作\s*者|著者|原著)\s*[:：=]|^文\s*[/／]').hasMatch(s)) {
      author = cleanAuthor(s);
    }
    if (author.isNotEmpty && name.isNotEmpty) break;
  }
  return (
    name: name.isEmpty ? file.name : name,
    author: author.isEmpty ? file.author : author,
  );
}
