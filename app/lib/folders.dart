import 'dart:convert';

import 'library.dart';

const sep = '\u001f';
String parentOf(String p) => p.contains(sep) ? p.split(sep).first : '';
String leaf(String path) => path.split(sep).last;
String displayPath(String path) =>
    path.isEmpty ? '未归类' : path.replaceAll(sep, ' / ');
bool inside(String path, String root) =>
    path == root || path.startsWith('$root$sep');

class Folders {
  final Library db;
  late Set<String> paths;
  Folders(this.db) {
    paths = {
      ...List<String>.from(jsonDecode(db.pref('folders', '[]'))),
      for (final b in db.books)
        if (b.group.isNotEmpty) b.group,
    };
    paths.addAll(paths.map(parentOf).where((p) => p.isNotEmpty).toList());
  }
  List<String> children(String root) =>
      paths.where((p) => parentOf(p) == root).toList()..sort();
  String pathFor(String root, String name) {
    if (root.isNotEmpty && (!paths.contains(root) || root.contains(sep)))
      throw const FormatException('最多两层文件夹');
    if (name.trim().isEmpty || name.contains(sep) || name.contains('/'))
      throw const FormatException('请填写有效名称');
    return root.isEmpty ? name.trim() : root + sep + name.trim();
  }

  void create(String root, String name) {
    final p = pathFor(root, name);
    if (paths.contains(p)) throw const FormatException('已有同名文件夹');
    commit({...paths, p}, {});
  }

  void change(String from, {String? to}) {
    if (!paths.contains(from) || from == to) return;
    final mapping = <String, String>{from: to ?? parentOf(from)};
    if (to != null &&
        (inside(to, from) || pathFor(parentOf(to), leaf(to)) != to))
      throw const FormatException('不能移入自身或子目录');
    for (final child in children(from)) {
      if (to != null && to.contains(sep))
        throw const FormatException('移动后会超过两层');
      mapping[child] = to == null ? leaf(child) : to + sep + leaf(child);
    }
    final next = paths.difference(mapping.keys.toSet());
    for (final e in mapping.entries) {
      if (e.key == from && to == null) continue;
      if (!next.add(e.value)) throw const FormatException('目标位置已有同名文件夹');
    }
    commit(next, mapping);
  }

  void commit(Set<String> next, Map<String, String> mapping) {
    db.saveFolders(next, {
      for (final b in db.books)
        if (mapping.containsKey(b.group)) b: mapping[b.group]!,
    });
    paths = next;
  }
}

({String name, String author}) parseName(String value) {
  final match = RegExp(r'^《([^》]+)》\s*(.*)$').firstMatch(value);
  if (match == null) return (name: value, author: '');
  return (name: match[1]!, author: cleanAuthor(match[2]!));
}

String cleanAuthor(String value) => value
    .replaceFirst(
      RegExp(r'^(?:[（(【\[][^）)】\]]*[）)】\]]\s*)*(?:作\s*者\s*[：:]?\s*)?'),
      '',
    )
    .trim();
