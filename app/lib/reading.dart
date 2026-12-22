import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'appearance.dart';
import 'pages.dart';
import 'epub_screen.dart';
import 'pdf_screen.dart';

import 'library.dart';
import 'reader_sync.dart';
import 'content.dart';

class Reading extends StatefulWidget {
  final Library db;
  final Book book;
  const Reading(this.db, this.book, {super.key});
  @override
  State<Reading> createState() => _ReadingState();
}

class _ReadingState extends State<Reading> with WidgetsBindingObserver {
  final scroll = ScrollController();
  late final String path = widget.db.file(widget.book).path;
  late final BookFormat format = widget.book.format;
  List<Section> sections = [];
  int current = 0;
  String? body, error, pending;

  bool controls = true, restoring = false;
  Timer? delay;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (txt) {
      prefs.bind(turn);
      prefs.loadFont().then((_) {
        if (mounted) load();
      });
    }
  }

  static const bridge = MethodChannel('qiye/files');
  final textKey = GlobalKey();
  String get normalized => '$path.utf8';
  bool get txt => format == BookFormat.txt;
  String detected = '';
  int? visibleByte;
  Size? screen;
  int generation = 0;
  final cache = <int, String>{};
  RenderParagraph? get paragraph {
    final node = textKey.currentContext?.findRenderObject();
    return node is RenderParagraph && node.hasSize ? node : null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = MediaQuery.sizeOf(context);
    if (!prefs.paged && screen != null && next != screen && body != null && txt)
      restore(0, visibleByte);
    screen = next;
  }

  Future<void> load({bool convert = false}) async {
    final g = ++generation;
    cache.clear();
    try {
      if (txt) {
        final b = widget.book;
        if (convert ||
            widget.db.pref('sourceEncoding:${b.id}', '') != b.encoding ||
            !await File(normalized).exists()) {
          detected = (await bridge.invokeMethod<String>('normalize', {
            'path': path,
            'encoding': b.encoding,
          }))!;
          if (!mounted || g != generation) return;
          widget.db.prefer('encoding:${b.id}', detected);
          widget.db.prefer('sourceEncoding:${b.id}', b.encoding);
        } else {
          detected = widget.db.pref('encoding:${b.id}', b.encoding);
        }
      }
      final toc = txt
          ? await compute(cachedIndex, (normalized, widget.book.rule))
          : await compute(indexEpub, path);
      if (!mounted || generation != g) return;
      sections = toc;
      final anchor = widget.book.anchor;
      if (txt && anchor.startsWith('utf8:')) {
        final pos = int.tryParse(anchor.substring(5)) ?? 0;
        await showSection(chapterAt(toc, pos), 0, pos);
      } else {
        final saved = anchor.split('|');
        final i = toc.indexWhere((s) => keyOf(s) == saved.first);
        final legacy = int.tryParse(saved.first.replaceFirst('byte:', '')) ?? 0;
        await showSection(
          i < 0 ? (txt ? chapterAt(toc, legacy) : 0) : i,
          i < 0 ? 0 : double.tryParse(saved.last) ?? 0,
        );
      }
    } catch (_) {
      if (mounted && generation == g)
        setState(
          () => error = txt ? '无法解码。请从右上角调整编码或分章规则。' : '打开失败，请检查文件是否完整。',
        );
    }
  }

  Future<void> options() async {
    final b = widget.book;
    String encoding = b.encoding, rule = b.rule;
    String? issue;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, rebuild) => AlertDialog(
          title: const Text('文本解析'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<String>(
                  value: encoding,
                  isExpanded: true,
                  items: [
                    for (final e in [
                      '自动',
                      'UTF-8',
                      'GBK',
                      'GB18030',
                      'UTF-16LE',
                      'UTF-16BE',
                    ])
                      DropdownMenuItem(
                        value: e,
                        child: Text(
                          e == '自动' && detected.isNotEmpty
                              ? '自动 · $detected'
                              : e,
                        ),
                      ),
                  ],
                  onChanged: (v) => rebuild(() => encoding = v!),
                ),
                TextFormField(
                  initialValue: rule,
                  maxLength: 160,
                  onChanged: (v) => rule = v.trim(),
                  decoration: InputDecoration(
                    labelText: '章节标题正则',
                    hintText: '留空使用默认规则',
                    helperText: '示例  ^卷[一二三四五六七八九十]+',
                    errorText: issue,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  if (rule.isNotEmpty && RegExp(rule).hasMatch(''))
                    throw const FormatException();
                } on FormatException {
                  rebuild(() => issue = '请输入有效且不匹配空行的正则');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('重新解析'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await flush();
    if (!mounted) return;
    final changed = encoding != b.encoding || error != null;
    b.encoding = encoding;
    b.rule = rule;
    widget.db.edit(b);
    revision++;
    setState(() {
      sections = [];
      body = null;
      error = null;
    });
    await load(
      convert: changed || !await File(normalized).exists() || detected.isEmpty,
    );
  }

  Future<void> search() async {
    String keyword = '';
    Future<List<Hit>>? task;
    final hit = await showModalBottomSheet<Hit>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, rebuild) {
          void run() {
            if (keyword.isNotEmpty)
              rebuild(() => task = compute(searchNovel, (normalized, keyword)));
          }

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * .6,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: TextField(
                      autofocus: true,
                      onChanged: (v) => keyword = v.trim(),
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => run(),
                      decoration: InputDecoration(
                        hintText: '搜索全书，最多显示 200 处',
                        suffixIcon: IconButton(
                          onPressed: run,
                          icon: const Icon(Icons.search_rounded),
                        ),
                      ),
                    ),
                  ),
                  if (task != null)
                    Expanded(
                      child: FutureBuilder<List<Hit>>(
                        future: task,
                        builder: (_, snap) {
                          if (snap.hasError)
                            return const Center(child: Text('搜索失败'));
                          if (snap.connectionState != ConnectionState.done)
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          final results = snap.data!;
                          if (results.isEmpty)
                            return const Center(child: Text('未找到相关内容'));
                          return ListView.builder(
                            itemCount: results.length,
                            itemBuilder: (_, i) {
                              final h = results[i];
                              return ListTile(
                                title: Text(
                                  sections[chapterAt(sections, h.byte)].title,
                                ),
                                subtitle: Text(
                                  h.excerpt,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => Navigator.pop(ctx, h),
                              );
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (hit != null && mounted)
      await showSection(chapterAt(sections, hit.byte), 0, hit.byte);
  }

  String keyOf(Section s) => format == BookFormat.txt
      ? 'byte:${s.start}'
      : Uri.encodeComponent(s.resource);
  double get fraction =>
      scroll.hasClients && scroll.position.maxScrollExtent > 0
      ? (scroll.offset / scroll.position.maxScrollExtent)
            .clamp(0.0, 1.0)
            .toDouble()
      : 0.0;

  void restore(double ratio, [int? byte]) {
    if (prefs.paged) {
      layout = null;
      startByte = byte;
      startRatio = ratio;
      visibleByte = byte;
      restoring = false;
      return;
    }
    restoring = true;
    final id = revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || id != revision) return;
      if (scroll.hasClients) {
        final max = scroll.position.maxScrollExtent;
        double target = max * ratio.clamp(0.0, 1.0);
        final render = paragraph;
        if (txt && byte != null && render != null && body != null) {
          final pos = offsetAt(body!, byte - sections[current].start);
          target = render
              .getOffsetForCaret(TextPosition(offset: pos), Rect.zero)
              .dy;
        }
        scroll.jumpTo(target.clamp(0.0, max).toDouble());
      }
      restoring = false;
      record();
    });
  }

  Future<void> showSection(int i, [double ratio = 0, int? byte]) async {
    if (i < 0 || i >= sections.length || changing) return;
    flush();
    changing = true;
    final id = revision + 1;
    try {
      final text =
          cache[i] ??
          await (txt
              ? readText(normalized, sections[i])
              : readEpub(path, sections[i]));
      if (!mounted) return;
      changing = false;
      revision = id;
      current = i;
      error = null;
      cache.clear();
      setState(() => body = text);
      restore(ratio, byte);
      if (txt) {
        for (final next in [i + 1, i - 1]) {
          if (next < 0 || next >= sections.length || revision != id) continue;
          try {
            final value = await readText(normalized, sections[next]);
            if (mounted && revision == id) cache[next] = value;
          } catch (_) {}
        }
      }
    } catch (_) {
      changing = false;
      if (mounted) setState(() => error = '本节无法读取，请切换章节或检查文件编码。');
    }
  }

  void record() {
    if (restoring || body == null) return;
    final b = widget.book;
    if (txt) {
      final render = paragraph;
      if (render == null || !scroll.hasClients) return;
      final at = render
          .getPositionForOffset(Offset(0, scroll.offset + 1))
          .offset;
      final byte = sections[current].start + bytesAt(body!, at);
      visibleByte = byte;
      b.progress = (100 * byte / sections.last.end).floor();
      schedule('utf8:$byte');
    } else {
      b.progress = (100 * (current + fraction) / sections.length).floor();
      schedule('${keyOf(sections[current])}|${fraction.toStringAsFixed(7)}');
    }
  }

  void schedule(String anchor) {
    pending = anchor;
    delay?.cancel();
    delay = Timer(const Duration(milliseconds: 350), flush);
  }

  Future<void> flush() async {
    delay?.cancel();
    final value = pending;
    if (value == null) return;
    pending = null;
    try {
      await widget.db.mark(widget.book, value);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('保存阅读进度失败')));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) flush();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    flush();
    auto?.cancel();
    if (txt) prefs.release();
    scroll.dispose();
    super.dispose();
  }

  late final Appearance prefs = Appearance(widget.db);
  List<int> pages = [0];
  int page = 0, direction = 1;
  double drag = 0;
  bool changing = false;
  Object? layout;
  int? startByte;
  double startRatio = 0;
  Timer? auto;

  void locate() {
    final at = sections[current].start + bytesAt(body!, pages[page]);
    visibleByte = at;
    widget.book.progress = (100 * at / sections.last.end).floor();
    schedule('utf8:$at');
  }

  Future<void> turn(int d) async {
    if (!mounted ||
        changing ||
        body == null ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    direction = d;
    if (prefs.paged) {
      final next = page + d;
      if (next >= 0 && next < pages.length) {
        setState(() => page = next);
        locate();
        return;
      }
    } else if (scroll.hasClients) {
      final pos = scroll.position;
      final target = (pos.pixels + d * (pos.viewportDimension - 36))
          .clamp(0.0, pos.maxScrollExtent)
          .toDouble();
      if ((target - pos.pixels).abs() > 1) {
        await scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 190),
          curve: Curves.easeOut,
        );
        return;
      }
    }
    if (current + d < 0 || current + d >= sections.length) {
      auto?.cancel();
      return;
    }
    await showSection(current + d, d < 0 ? 1 : 0);
  }

  Future<void> customize() async {
    final saved = visibleByte;
    await prefs.settings(context, () {
      if (!mounted) return;
      setState(() {
        layout = null;
        startByte = saved;
      });
      if (body != null && !prefs.paged) restore(0, saved);
    });
  }

  void autoTurn() {
    if (auto?.isActive == true) {
      setState(() => auto?.cancel());
      return;
    }
    setState(
      () => auto = Timer.periodic(const Duration(seconds: 22), (_) => turn(1)),
    );
  }

  Widget textView(BuildContext ctx, BoxConstraints box) {
    final data = body!;
    final style = prefs.style;
    Widget child;
    if (prefs.paged) {
      final width = box.maxWidth - 2 * prefs.margin;
      final key = (
        revision,
        width,
        box.maxHeight,
        style,
        MediaQuery.textScalerOf(ctx),
      );
      if (layout != key) {
        layout = key;
        pages = paginate(
          data,
          style,
          width,
          box.maxHeight - 32,
          MediaQuery.textScalerOf(ctx),
        );
        final at = startByte ?? visibleByte;
        final offset = at == null
            ? (data.length * startRatio).round()
            : offsetAt(data, at - sections[current].start);
        page = pages
            .lastIndexWhere((start) => start <= offset)
            .clamp(0, pages.length - 1)
            .toInt();
        startByte = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && layout == key && body != null && prefs.paged) {
            locate();
            setState(() {});
          }
        });
      }
      child = ClipRect(
        child: PaperPages(
          Container(
            key: ValueKey((revision, page)),
            color: prefs.paper,
            padding: EdgeInsets.symmetric(
              horizontal: prefs.margin,
              vertical: 16,
            ),
            alignment: Alignment.topLeft,
            child: Text(
              data.substring(
                pages[page],
                page + 1 < pages.length ? pages[page + 1] : null,
              ),
              style: style,
              overflow: TextOverflow.clip,
            ),
          ),
          prefs.mode,
          direction,
        ),
      );
    } else {
      child = NotificationListener<ScrollNotification>(
        onNotification: (e) {
          if (e is ScrollUpdateNotification) record();
          if (e is OverscrollNotification && e.dragDetails != null)
            drag += e.overscroll;
          if (e is ScrollStartNotification) drag = 0;
          if (e is ScrollEndNotification && drag.abs() > 55) {
            final d = drag.sign.toInt();
            drag = 0;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) turn(d);
            });
          }
          return false;
        },
        child: SingleChildScrollView(
          controller: scroll,
          physics: const AlwaysScrollableScrollPhysics(
            parent: ClampingScrollPhysics(),
          ),
          padding: EdgeInsets.symmetric(horizontal: prefs.margin, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(data, key: textKey, style: style),
              if (current + 1 < sections.length)
                TextButton(onPressed: () => turn(1), child: const Text('下一节')),
            ],
          ),
        ),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        final n = prefs.tap(d.localPosition.dx / box.maxWidth);
        if (n == 0) {
          setState(() => controls = !controls);
        } else {
          turn(n);
        }
      },
      onHorizontalDragStart: (_) => drag = 0,
      onHorizontalDragCancel: () => drag = 0,
      onHorizontalDragUpdate: (e) => drag += e.delta.dx,
      onHorizontalDragEnd: (e) {
        final speed = e.primaryVelocity ?? 0;
        if (speed.abs() > 430 || drag.abs() > box.maxWidth * .19)
          turn((speed.abs() > 430 ? speed : drag) > 0 ? -1 : 1);
        drag = 0;
      },
      child: SizedBox.expand(child: child),
    );
  }

  Future<void> contents() async {
    final index = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListView.builder(
        itemCount: sections.length,
        itemExtent: 56,
        controller: ScrollController(
          initialScrollOffset: (current > 2 ? current - 2 : 0) * 56.0,
        ),
        itemBuilder: (_, i) => ListTile(
          selected: i == current,
          title: Text(sections[i].title, overflow: TextOverflow.ellipsis),
          onTap: () => Navigator.pop(ctx, i),
        ),
      ),
    );
    if (index != null && mounted) showSection(index);
  }

  @override
  Widget build(BuildContext context) {
    if (format == BookFormat.pdf) return PdfScreen(widget.db, widget.book);
    if (!txt) return EpubScreen(widget.db, widget.book);
    return Scaffold(
      backgroundColor: prefs.paper,
      body: SafeArea(
        child: Column(
          children: [
            if (controls || error != null)
              Row(
                children: [
                  BackButton(color: prefs.ink),
                  Expanded(
                    child: Text(
                      widget.book.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: prefs.ink),
                    ),
                  ),
                  if (body != null)
                    IconButton(
                      color: prefs.ink,
                      tooltip: '全文搜索',
                      onPressed: search,
                      icon: const Icon(Icons.search_rounded),
                    ),
                  if (body != null || error != null)
                    IconButton(
                      color: prefs.ink,
                      tooltip: '编码与分章',
                      onPressed: options,
                      icon: const Icon(Icons.tune_rounded),
                    ),
                ],
              ),
            if (body != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        sections[current].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: prefs.ink.withAlpha(155),
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (prefs.paged)
                      Text(
                        '${page + 1} / ${pages.length}',
                        style: TextStyle(color: prefs.ink, fontSize: 12),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: error != null
                  ? Center(
                      child: Text(error!, style: TextStyle(color: prefs.ink)),
                    )
                  : body == null
                  ? const Center(child: CircularProgressIndicator())
                  : LayoutBuilder(builder: textView),
            ),
            if (controls && body != null)
              IconTheme(
                data: IconThemeData(color: prefs.ink),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      onPressed: contents,
                      tooltip: '目录',
                      icon: const Icon(Icons.toc_rounded),
                    ),
                    IconButton(
                      onPressed: () => showSection(current - 1),
                      tooltip: '上一节',
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Text(
                      '${current + 1} / ${sections.length}',
                      style: TextStyle(color: prefs.ink, fontSize: 12),
                    ),
                    IconButton(
                      onPressed: () => showSection(current + 1),
                      tooltip: '下一节',
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                    IconButton(
                      onPressed: autoTurn,
                      tooltip: '自动翻页 · 22 秒',
                      icon: Icon(
                        auto?.isActive == true
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                    ),
                    IconButton(
                      onPressed: customize,
                      tooltip: '阅读设置',
                      icon: const Icon(Icons.text_fields_rounded),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
