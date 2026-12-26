import 'novel.dart';

// Each displayed line remembers the original UTF-16 range. Disk anchors
// remain UTF-8 byte offsets, including when a line is hidden or indented.
class DisplayText {
  final String source;
  late final String text;
  final lines = <(int, int, int)>[];
  static final ad = RegExp(
    r'^(?:更多精校小说尽在知轩藏书下载[：:]?\s*(?:https?://\S+)?|(?:https?://)?(?:www\.)?zxcs\.(?:zip|me|info|xyz|txt)/?|[=＊_*─—\-]{6,})$',
    caseSensitive: false,
  );
  static final heading = RegExp(
    r'^(?:第[零一二三四五六七八九十百千万两〇0-9]+[卷部章节回篇]|《|作者[：:]|内容简介|序章|楔子|尾声)',
  );
  DisplayText(
    this.source, {
    required bool clean,
    required bool indent,
    required bool gap,
    bool normalize = false,
  }) {
    final buf = StringBuffer();
    int at = 0;
    bool empty = false;
    for (final line in source.split('\n')) {
      final start = at;
      at += line.length + 1;
      final trimmed = line.trim();
      if (clean && ad.hasMatch(trimmed)) continue;
      if ((normalize || gap || clean && (empty || buf.isEmpty)) &&
          trimmed.isEmpty)
        continue;
      empty = trimmed.isEmpty;
      if (lines.isNotEmpty) buf.write(gap ? '\n\u200b\n' : '\n');
      final pad = indent && !empty && !heading.hasMatch(trimmed);
      final displayed = pad ? line.trimLeft() : line;
      if (pad) buf.write('\u2060　　');
      lines.add((
        buf.length,
        start + line.length - displayed.length,
        displayed.length,
      ));
      buf.write(displayed);
    }
    text = buf.toString();
  }
  int _map(int pos, bool forward) {
    if (lines.isEmpty) return 0;
    int lo = 0, hi = lines.length;
    while (lo + 1 < hi) {
      final mid = (lo + hi) ~/ 2;
      if ((forward ? lines[mid].$2 : lines[mid].$1) <= pos) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final (v, s, len) = lines[lo];
    final delta = pos - (forward ? s : v);
    if (forward && delta > len && lo + 1 < lines.length)
      return lines[lo + 1].$1;
    return (forward ? v : s) + delta.clamp(0, len).toInt();
  }

  int position(int byte) => _map(offsetAt(source, byte), true);
  int byte(int offset) => bytesAt(source, _map(offset, false));
}
