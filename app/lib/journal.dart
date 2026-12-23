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
  final now = DateTime.now();
  final days = <String, int>{};
  final totals = <(Book, int)>[];
  for (final b in db.books) {
    int sum = 0;
    db.times(b).forEach((k, v) {
      days[k] = (days[k] ?? 0) + v;
      sum += v;
    });
    if (sum > 0) totals.add((b, sum));
  }
  totals.sort((a, b) => b.$2.compareTo(a.$2));
  final week = [
    for (int i = 0; i < 7; i++)
      dayKey(DateTime(now.year, now.month, now.day - i)),
  ];
  final max = week.fold<int>(1, (n, k) => (days[k] ?? 0) > n ? days[k]! : n);
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('阅读统计')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              '今天  ${durationText(days[week.first] ?? 0)}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              '累计阅读 ${days.length} 天 · ${durationText(days.values.fold<int>(0, (sum, v) => sum + v))}',
            ),
            const SizedBox(height: 24),
            const Text('最近七天'),
            const SizedBox(height: 12),
            for (final k in week)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Text(k.substring(5)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: (days[k] ?? 0) / max,
                        borderRadius: BorderRadius.circular(6),
                        minHeight: 8,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(durationText(days[k] ?? 0)),
                  ],
                ),
              ),
            const SizedBox(height: 24),
            const Text('按书籍统计'),
            for (final (b, n) in totals)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(b.title),
                subtitle: Text('${db.notes(b).length} 条书签笔记'),
                trailing: Text(durationText(n)),
              ),
            const Text(
              '仅记录阅读页在前台的时间，包含阅读菜单和朗读。',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );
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
}) async {
  final rows = db.notes(b);
  final choice = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, refresh) {
        Future<void> edit(int? i) async {
          final item = i == null
              ? {'anchor': anchor, 'label': label, 'note': ''}
              : rows[i];
          String note = item['note']!;
          final action = await showDialog<String>(
            context: ctx,
            builder: (dialog) => AlertDialog(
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
                  leading: const Icon(Icons.record_voice_over_outlined),
                  onTap: () => Navigator.pop(ctx, 'speech'),
                ),
                if (options != null)
                  ListTile(
                    title: const Text('编码与分章'),
                    leading: const Icon(Icons.tune),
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
                      icon: const Icon(Icons.edit_outlined),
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
    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SpeechPanel(text),
    );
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
