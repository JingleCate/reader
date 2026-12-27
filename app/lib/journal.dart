import 'glass.dart';
import 'package:forui/forui.dart' as f;
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'library.dart';

const localChannel = MethodChannel('qiye/local');

String dayKey(DateTime d) => d.toLocal().toIso8601String().substring(0, 10);

extension Journal on Library {
  List<Map<String, String>> notes(Book b) => [
    for (final row in jsonDecode(pref('marks:${b.id}', '[]')))
      Map<String, String>.from(row),
  ];
  void writeNotes(Book b, List<Map<String, String>> rows) =>
      prefer('marks:${b.id}', jsonEncode(rows));
  Map<String, int> times(Book b) =>
      Map<String, int>.from(jsonDecode(pref('time:${b.id}', '{}')));
  void logTime(Book b, DateTime end, int ms) {
    if (ms <= 0) return;
    final data = times(b);
    while (ms > 0) {
      final last = end.subtract(const Duration(milliseconds: 1)).toLocal();
      final key = dayKey(last);
      final amount = end
          .difference(DateTime(last.year, last.month, last.day))
          .inMilliseconds
          .clamp(1, ms)
          .toInt();
      data[key] = (data[key] ?? 0) + amount;
      ms -= amount;
      end = end.subtract(Duration(milliseconds: amount));
    }
    prefer('time:${b.id}', jsonEncode(data));
  }
}

class ReadingClock {
  final Library db;
  final Book book;
  final Stopwatch elapsed;
  ReadingClock(this.db, this.book, {Stopwatch? watch})
    : elapsed = watch ?? Stopwatch();
  void active(bool on) {
    if (on) {
      elapsed.start();
    } else {
      elapsed.stop();
      checkpoint();
    }
  }

  void checkpoint() {
    final ms = elapsed.elapsedMilliseconds;
    elapsed.reset();
    if (ms > 0) db.logTime(book, DateTime.now(), ms);
  }
}

class TimedReading extends StatefulWidget {
  final Library db;
  final Book book;
  final Widget child;
  const TimedReading(this.db, this.book, this.child, {super.key});
  @override
  State<TimedReading> createState() => _TimedReadingState();
}

class _TimedReadingState extends State<TimedReading>
    with WidgetsBindingObserver {
  late final clock = ReadingClock(widget.db, widget.book);
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    clock.active(
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );
    timer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => clock.checkpoint(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      clock.active(state == AppLifecycleState.resumed);
  @override
  void dispose() {
    timer.cancel();
    clock.active(false);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

String durationText(int ms) {
  final d = Duration(milliseconds: ms);
  if (d.inMinutes == 0) return '${d.inSeconds} 秒';
  return '${d.inHours > 0 ? "${d.inHours} 小时 " : ""}${d.inMinutes % 60} 分钟';
}

Future<void> statistics(BuildContext context, Library db) async {
  await Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => ReadingStats(db)),
  );
}

class ReadingStats extends StatefulWidget {
  const ReadingStats(this.db, {super.key});
  final Library db;
  @override
  State<ReadingStats> createState() => _ReadingStatsState();
}

class _ReadingStatsState extends State<ReadingStats> {
  final now = DateTime.now();
  late final times = {for (final b in widget.db.books) b: widget.db.times(b)};
  int range = 0;
  String? selected;
  String ago(int d) => dayKey(DateTime(now.year, now.month, now.day - d));
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final accent = colors.brightness == Brightness.dark
        ? const Color(0xffa8c3ef)
        : const Color(0xff385f94);
    final days = <String, int>{};
    final rank = <(Book, int)>[];
    final period = [7, 30, 0][range];
    final from = period == 0 ? '' : ago(period - 1);
    for (final e in times.entries) {
      int sum = 0;
      for (final t in e.value.entries) {
        if (t.value <= 0 || t.key.compareTo(ago(0)) > 0) continue;
        days[t.key] = (days[t.key] ?? 0) + t.value;
        if (t.key.compareTo(from) >= 0) sum += t.value;
      }
      if (sum > 0) rank.add((e.key, sum));
    }
    rank.sort((a, b) => b.$2.compareTo(a.$2));
    final total = rank.fold<int>(0, (v, e) => v + e.$2);
    final active = days.keys.where((d) => d.compareTo(from) >= 0).length;
    int streak = 0;
    while (days.containsKey(ago(streak))) {
      streak++;
    }
    final count = period == 0 ? 91 : period;
    final dates = [for (int i = count - 1; i >= 0; i--) ago(i)];
    final peak = dates.fold<int>(
      1,
      (m, d) => (days[d] ?? 0) > m ? days[d]! : m,
    );
    final day = selected ?? dates.last;
    const heading = TextStyle(fontWeight: FontWeight.w600, fontSize: 17);
    Widget metric(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          FittedBox(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
            ),
          ),
        ],
      ),
    );
    Widget point(String d) {
      final n = days[d] ?? 0;
      final ratio = n / peak;
      final chosen = d == day;
      final color = n == 0
          ? colors.onSurface.withValues(alpha: .07)
          : accent.withValues(
              alpha: period == 7 ? (chosen ? 1 : .68) : .25 + .75 * ratio,
            );
      return Semantics(
        button: true,
        selected: chosen,
        label: d + ' ' + durationText(n),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => selected = d),
          child: period == 7
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (n > 0)
                      FittedBox(
                        child: Text(
                          n < 60000 ? '<1' : (n ~/ 60000).toString(),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    const SizedBox(height: 6),
                    Container(
                      width: 22,
                      height: 4 + 86 * ratio,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      d.substring(8),
                      style: TextStyle(
                        color: chosen ? accent : colors.onSurface,
                        fontWeight: chosen ? FontWeight.bold : null,
                      ),
                    ),
                  ],
                )
              : Container(
                  margin: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                    border: chosen
                        ? Border.all(color: colors.onSurface, width: 1.5)
                        : null,
                  ),
                ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: colors.surfaceContainerLow,
      appBar: AppBar(
        title: const Text('阅读统计'),
        backgroundColor: colors.surfaceContainerLow,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            GlassTabs(
              const ['近 7 天', '近 30 天', '累计'],
              range,
              (i) => setState(() {
                range = i;
                selected = null;
              }),
            ),
            const SizedBox(height: 24),
            Text(
              ['近 7 天阅读', '近 30 天阅读', '累计阅读'][range],
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            Text(
              durationText(total),
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w600,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                metric('阅读天数', '$active 天'),
                metric(
                  '日均阅读',
                  durationText(
                    total ~/
                        (period == 0 ? (active == 0 ? 1 : active) : period),
                  ),
                ),
                metric('连续至今', '$streak 天'),
              ],
            ),
            const SizedBox(height: 22),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          ['每日时长', '阅读日历', '最近 13 周'][range],
                          style: heading,
                        ),
                      ),
                      Text(
                        period == 7 ? '分钟' : '颜色越深，阅读越久',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (period == 7)
                    SizedBox(
                      height: 156,
                      child: Row(
                        children: [
                          for (final d in dates) Expanded(child: point(d)),
                        ],
                      ),
                    )
                  else
                    for (int r = 0; r < (period == 0 ? 7 : 3); r++)
                      Row(
                        children: [
                          for (int j = 0; j < (period == 0 ? 13 : 10); j++)
                            Expanded(
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: point(
                                  dates[period == 0 ? j * 7 + r : r * 10 + j],
                                ),
                              ),
                            ),
                        ],
                      ),
                  const SizedBox(height: 16),
                  Text(
                    (day == ago(0)
                            ? '今天'
                            : day.substring(5).replaceAll('-', ' 月 ') + ' 日') +
                        '   ' +
                        durationText(days[day] ?? 0),
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text('书籍时长 · ${rank.length} 本', style: heading),
            if (rank.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('这段时间还没有阅读记录'),
              ),
            for (final (b, n) in rank)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            b.title,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Text(durationText(n)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: n / total,
                      minHeight: 6,
                      color: accent,
                      backgroundColor: colors.onSurface.withValues(alpha: .07),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          '累计书签笔记 ${widget.db.notes(b).length}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const Spacer(),
                        Text(
                          '${(n * 100 / total).round()}%',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 24),
            Text(
              '统计阅读页在前台的时间，含菜单和朗读。累计日均按实际阅读天数计算。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> bookTools(
  BuildContext context,
  Library db,
  Book b,
  String anchor,
  String label,
  Future<void> Function(String) go,
  Future<String?> Function(int) text, {
  VoidCallback? options,
  String optionsLabel = '编码与分章',
}) async {
  final rows = db.notes(b);
  final choice = await qiyeSheet<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, refresh) {
        Future<void> edit(int? i) async {
          final item = i == null
              ? {'anchor': anchor, 'label': label, 'note': ''}
              : rows[i];
          String note = item['note']!;
          final action = await showDialog<String>(
            barrierColor: qiyeBarrier,
            context: ctx,
            builder: (dialog) => QiyeDialog(
              title: Text(i == null ? '添加书签' : '编辑书签'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item['label']!),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: note,
                      minLines: 2,
                      maxLines: 6,
                      maxLength: 2000,
                      decoration: const InputDecoration(hintText: '写下笔记（可选）'),
                      onChanged: (v) => note = v,
                    ),
                  ],
                ),
              ),
              actions: [
                if (i != null)
                  TextButton(
                    onPressed: () => Navigator.pop(dialog, 'delete'),
                    child: const Text('删除'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, 'save'),
                  child: const Text('保存'),
                ),
              ],
            ),
          );
          if (action == null || !ctx.mounted) return;
          refresh(() {
            if (action == 'delete') {
              rows.removeAt(i!);
            } else {
              item['note'] = note.trim();
              if (i == null) rows.insert(0, item);
            }
            db.writeNotes(b, rows);
          });
        }

        final existing = rows.indexWhere((e) => e['anchor'] == anchor);
        return SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .66,
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              children: [
                ListTile(
                  title: const Text('朗读与定时停止'),
                  leading: const Icon(f.FLucideIcons.headphones),
                  onTap: () => Navigator.pop(ctx, 'speech'),
                ),
                if (options != null)
                  ListTile(
                    title: Text(optionsLabel),
                    leading: const Icon(f.FLucideIcons.slidersHorizontal),
                    onTap: () => Navigator.pop(ctx, 'options'),
                  ),
                const Divider(),
                ListTile(
                  title: Text('书签与笔记 · ${rows.length}'),
                  trailing: TextButton(
                    onPressed: () => edit(existing < 0 ? null : existing),
                    child: Text(existing < 0 ? '添加书签' : '编辑此处'),
                  ),
                ),
                for (int i = 0; i < rows.length; i++)
                  ListTile(
                    title: Text(rows[i]['label']!),
                    subtitle: rows[i]['note']!.isEmpty
                        ? null
                        : Text(
                            rows[i]['note']!,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                    trailing: IconButton(
                      tooltip: '编辑书签',
                      icon: const Icon(f.FLucideIcons.pencil),
                      onPressed: () => edit(i),
                    ),
                    onTap: () => Navigator.pop(ctx, 'go:$i'),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'options') {
    options?.call();
    return;
  }
  if (choice == 'speech') {
    await qiyeSheet(context: context, builder: (_) => SpeechPanel(text));
  } else {
    await go(rows[int.parse(choice.substring(3))]['anchor']!);
  }
}

Iterable<String> speechChunks(String text) sync* {
  for (int i = 0; i < text.length;) {
    var end = (i + 220).clamp(0, text.length).toInt();
    if (end < text.length) {
      final split = text.lastIndexOf(RegExp('[。！？；！\\n]'), end - 1);
      if (split >= i + 40) end = split + 1;
      if ((text.codeUnitAt(end) & 0xfc00) == 0xdc00) end--;
    }
    final chunk = text.substring(i, end).trim();
    if (chunk.isNotEmpty) yield chunk;
    i = end;
  }
}

class SpeechPanel extends StatefulWidget {
  final Future<String?> Function(int) load;
  const SpeechPanel(this.load, {super.key});
  @override
  State<SpeechPanel> createState() => _SpeechPanelState();
}

class _SpeechPanelState extends State<SpeechPanel> with WidgetsBindingObserver {
  int part = 0, offset = 0, token = 0, minutes = 15;
  double speed = 1;
  List<String> chunks = [];
  bool playing = false;
  String message = '使用系统离线语音，关闭面板即停止';
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && playing) stop('已暂停');
  }

  void halt() {
    token++;
    timer?.cancel();
    playing = false;
    unawaited(localChannel.invokeMethod<void>('stop').catchError((_) {}));
  }

  void stop(String value) {
    halt();
    if (mounted) setState(() => message = value);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    halt();
    super.dispose();
  }

  Future<void> play() async {
    final id = ++token;
    setState(() {
      playing = true;
      message = '准备朗读…';
    });
    if (minutes > 0)
      timer = Timer(Duration(minutes: minutes), () => stop('已定时停止'));
    try {
      while (id == token && mounted) {
        if (offset >= chunks.length) {
          final data = await widget.load(part);
          if (id != token || !mounted) return;
          if (data == null) {
            part = 0;
            offset = 0;
            chunks = [];
            stop('已读完');
            return;
          }
          chunks = speechChunks(data).toList();
          offset = 0;
          if (chunks.isEmpty) {
            stop('当前没有可朗读的文字');
            return;
          }
          part++;
        }
        setState(() => message = chunks[offset]);
        final ok = await localChannel.invokeMethod<bool>('speak', {
          'text': chunks[offset],
          'rate': speed,
        });
        if (id != token || !mounted) return;
        if (ok != true) {
          stop('请检查系统朗读引擎和离线语音包');
          return;
        }
        offset++;
      }
    } catch (_) {
      if (id == token) stop('无法朗读，请检查书籍和系统语音设置');
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '系统朗读',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 14),
          Text(message, maxLines: 4, overflow: TextOverflow.ellipsis),
          Row(
            children: [
              Text('语速 ${speed.toStringAsFixed(1)}×'),
              Expanded(
                child: Slider(
                  min: .5,
                  max: 2,
                  divisions: 15,
                  value: speed,
                  onChanged: (v) => setState(() => speed = v),
                ),
              ),
            ],
          ),
          const Text('定时停止'),
          Wrap(
            spacing: 6,
            children: [
              for (final n in [0, 5, 15, 30, 60])
                ChoiceChip(
                  label: Text(n == 0 ? '不限' : '$n 分钟'),
                  selected: n == minutes,
                  onSelected: playing
                      ? null
                      : (_) => setState(() => minutes = n),
                ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: playing ? () => stop('已暂停') : play,
            child: Text(
              playing
                  ? '暂停'
                  : part == 0
                  ? '开始朗读'
                  : '继续朗读',
            ),
          ),
        ],
      ),
    ),
  );
}
