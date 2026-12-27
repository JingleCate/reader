import 'dart:io';
import 'dart:convert';

typedef Section = ({String title, int start, int end, String resource});

/// UTF-8 source offsets remain stable when the page width changes.
Future<List<Section>> indexText(String path, [String rule = ""]) async {
  final starts = <(String, int)>[];
  final heading = rule.isNotEmpty
      ? RegExp(rule)
      : RegExp(
          r'^(?:第[0-9零一二三四五六七八九十百千万两〇]+[章节卷回部篇].{0,70}|序章|序言|楔子|引子|尾声|后记|番外.{0,30})$',
        );
  int pos = 0, line = 0, block = 0;
  final prefix = <int>[];
  void finish() {
    if (prefix.length <= 300) {
      final text = utf8.decode(prefix).trim();
      if (text.isNotEmpty && heading.hasMatch(text)) {
        if (starts.isEmpty && line > 0) starts.add(('开篇', 0));
        if (starts.isNotEmpty &&
            starts.last.$1 == '正文 · 续读' &&
            starts.last.$2 >= line)
          starts.removeLast();
        starts.add((text, line));
        block = line;
      }
    }
    prefix.clear();
    line = pos;
  }

  await for (final data in File(path).openRead()) {
    for (final b in data) {
      if (pos - block >= 48 * 1024 && (b & 192) != 128 && b != 10) {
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

typedef Hit = ({int byte, String excerpt});

/// Byte offsets use the normalized UTF-8 copy. Section boundaries can change.
int chapterAt(List<Section> toc, int position) {
  var lo = 0, hi = toc.length;
  while (lo + 1 < hi) {
    final mid = (lo + hi) ~/ 2;
    if (toc[mid].start <= position) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return lo;
}

int bytesAt(String s, int offset) {
  int i = offset.clamp(0, s.length).toInt();
  if (i > 0 && i < s.length && (s.codeUnitAt(i) & 0xfc00) == 0xdc00) i--;
  return utf8.encode(s.substring(0, i)).length;
}

int offsetAt(String s, int byte) {
  final data = utf8.encode(s);
  var end = byte.clamp(0, data.length).toInt();
  while (end > 0 && end < data.length && (data[end] & 192) == 128) {
    end--;
  }
  return utf8.decode(data.sublist(0, end)).length;
}

Future<List<Hit>> searchNovel((String, String) request) async {
  final (path, word) = request;
  final pattern = utf8.encode(word);
  if (pattern.isEmpty) return [];
  final pi = List.filled(pattern.length, 0);
  for (int i = 1, j = 0; i < pattern.length; i++) {
    while (j > 0 && pattern[j] != pattern[i]) {
      j = pi[j - 1];
    }
    if (pattern[j] == pattern[i]) j++;
    pi[i] = j;
  }
  final matches = <int>[];
  int matched = 0, position = 0;
  outer:
  await for (final chunk in File(path).openRead()) {
    for (final b in chunk) {
      while (matched > 0 && b != pattern[matched]) {
        matched = pi[matched - 1];
      }
      if (b == pattern[matched]) matched++;
      position++;
      if (matched == pattern.length) {
        matches.add(position - matched);
        if (matches.length == 200) break outer;
        matched = pi[matched - 1];
      }
    }
  }
  final out = <Hit>[];
  final f = await File(path).open();
  try {
    for (final start in matches) {
      await f.setPosition(start < 42 ? 0 : start - 42);
      final snippet = utf8
          .decode(await f.read(126 + pattern.length), allowMalformed: true)
          .replaceAll('�', '')
          .replaceAll(RegExp(r'\s+'), ' ');
      out.add((byte: start, excerpt: snippet));
    }
  } finally {
    await f.close();
  }
  return out;
}

Future<List<Section>> cachedIndex((String, String) params) async {
  final (path, rule) = params;
  final cache = File('${path.substring(0, path.length - 5)}.index');
  final stamp = (await File(path).stat()).modified.microsecondsSinceEpoch;
  if (await cache.exists()) {
    try {
      final saved = jsonDecode(await cache.readAsString());
      if (saved['stamp'] == stamp && saved['rule'] == rule) {
        final rows = saved['rows'] as List;
        if (rows.isNotEmpty)
          return [
            for (final row in rows)
              (
                title: row[0] as String,
                start: row[1] as int,
                end: row[2] as int,
                resource: '',
              ),
          ];
      }
    } catch (_) {}
  }
  final toc = await indexText(path, rule);
  try {
    await cache.writeAsString(
      jsonEncode({
        'stamp': stamp,
        'rule': rule,
        'rows': [
          for (final s in toc) [s.title, s.start, s.end],
        ],
      }),
    );
  } on FileSystemException {}
  return toc;
}

final chapterNumber = RegExp(r'^第\s*[0-9０-９零一二三四五六七八九十百千万两〇]+\s*[章节回]');
bool isChapterLine(String line) =>
    line.length <= 70 &&
    chapterNumber.hasMatch(line) &&
    !RegExp(r'[。！？；，]$').hasMatch(line);
bool splitTitle(String first, String next, String label) {
  if (chapterNumber.firstMatch(first)?.end != first.length ||
      next.isEmpty ||
      next.length > 32 ||
      next.startsWith('[') ||
      isChapterLine(next) ||
      volumeHeading.hasMatch(next))
    return false;
  String compact(String s) => s.replaceAll(RegExp(r'\s+'), '');
  return compact(label) == compact(first + next) ||
      compact(label) == compact(next) ||
      next.length <= 16 && !RegExp(r'[。！？：；，“”……、,.!?]').hasMatch(next);
}

final volumeHeading = RegExp(r'^第[0-9零一二三四五六七八九十百千万两〇]+[卷部篇]');
bool volumeOnly(String title, String source) {
  final body = source.trim();
  return volumeHeading.hasMatch(title) &&
      body.startsWith(title) &&
      body
          .substring(title.length)
          .replaceAll(RegExp(r'[\s=_—*＊\-~～·　]'), '')
          .isEmpty;
}

Future<List<Section>> groupIndex((String, String, bool) input) async {
  final toc = await cachedIndex((input.$1, input.$2));
  final result = <Section>[];
  String label = '';
  for (int i = 0; i < toc.length; i++) {
    final s = toc[i];
    if (volumeHeading.hasMatch(s.title)) {
      label = input.$3 ? s.title : '';
      final raw = await readText(input.$1, s);
      final lineEnd = raw.indexOf('\n') + 1;
      if (lineEnd > 0 && !volumeOnly(s.title, raw)) {
        final split = s.start + utf8.encode(raw.substring(0, lineEnd)).length;
        if (split < s.end) {
          result.add((
            title: s.title,
            start: s.start,
            end: split,
            resource: label,
          ));
          result.add((title: '卷首', start: split, end: s.end, resource: label));
          continue;
        }
      }
    } else if (input.$3 &&
        input.$2.isEmpty &&
        s.title == '开篇' &&
        i < toc.length - 1 &&
        s.end - s.start <= 4096 &&
        RegExp(r'^[\s=_—*＊\-~～·　]*$').hasMatch(await readText(input.$1, s))) {
      continue;
    }
    result.add((title: s.title, start: s.start, end: s.end, resource: label));
  }
  return result;
}
