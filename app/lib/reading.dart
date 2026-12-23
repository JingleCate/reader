import 'journal.dart';
import 'typeset.dart';
import 'glass.dart';
import 'chapter_drawer.dart';

import 'package:forui/forui.dart' as f;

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
  final scroll = ScrollController(keepScrollOffset: false);
  late final String path = widget.db.file(widget.book).path;
  late final BookFormat format = widget.book.format;
  List<Section> sections = [];
  int current = 0;
  String? body, error, pending;

  bool controls = false, restoring = false;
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

  String get normalized => '$path.utf8';
  bool get txt => format == BookFormat.txt;
  String detected = '';
  int? visibleByte;
  Size? screen;
  int generation = 0;
  final cache = <int, String>{};
  final typeset = <int, DisplayText>{};
  late bool clean = widget.db.pref('cleanup', '智能清理') == '智能清理';
  DisplayText display(int i) => typeset.putIfAbsent(
    i,
    () => DisplayText(
      cache[i]!,
      clean: clean,
      indent: prefs.indent,
      gap: prefs.gap,
    ),
  );
  void trimLayouts() => typeset.removeWhere((i, _) => !cache.containsKey(i));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = MediaQuery.sizeOf(context);
    if (!prefs.paged &&
        screen != null &&
        next != screen &&
        body != null &&
        txt) {
      origin = current;
      revision++;
      keys.clear();
      restore(0, visibleByte);
    }
    screen = next;
  }

  Future<void> load({bool convert = false}) async {
    changing = false;
    final g = ++generation;
    prefetchRun++;
    measured.clear();
    cache.clear();
    typeset.clear();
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
          ? await compute(groupIndex, (
              normalized,
              widget.book.rule,
              widget.db.pref("chapters", "自动识别") == "自动识别",
            ))
          : await compute(indexEpub, path);
      if (!mounted || generation != g) return;
      if (txt && clean && toc.first.title == '开篇') {
        final first = DisplayText(
          await readText(normalized, toc.first),
          clean: true,
          indent: false,
          gap: false,
        ).text.trim();
        if (!mounted || generation != g) return;
        if (first.isEmpty && toc.length > 1) toc.removeAt(0);
        if (first.isNotEmpty) {
          final b = widget.book;
          final author = RegExp(
            r'^作者[：:] *([^\r\n]{1,48})',
            multiLine: true,
          ).firstMatch(first)?.group(1)?.trim();
          final intro = RegExp(
            r'(?:内容简介|作品简介)[：:]?\s*([\s\S]{1,1000})',
          ).firstMatch(first)?.group(1)?.trim();
          if (b.author.isEmpty && author != null) b.author = author;
          if (b.description.isEmpty && intro != null) b.description = intro;
          if (author != null || intro != null) widget.db.edit(b);
        }
      }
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
  final deck = GlobalKey<PaperPagesState>();
  final viewport = GlobalKey();
  final keys = <int, GlobalKey>{};
  final measured = <int, List<int>>{};
  int origin = 0, prefetchRun = 0;
  Object? metrics;
  bool tracking = false, rebasing = false;
  RenderParagraph? paragraphAt(int i) {
    final node = keys[i]?.currentContext?.findRenderObject();
    return node is RenderParagraph && node.attached && node.hasSize
        ? node
        : null;
  }

  Future<void> prefetch(int center) async {
    final token = ++prefetchRun;
    final radius = prefs.paged ? 1 : 3;
    for (int distance = 1; distance <= radius; distance++) {
      for (final i in [center + distance, center - distance]) {
        if (i < 0 || i >= sections.length || cache.containsKey(i)) continue;
        try {
          final text = await readText(normalized, sections[i]);
          if (!mounted || token != prefetchRun) return;
          setState(() => cache[i] = text);
        } on FileSystemException {
          continue;
        }
      }
    }
  }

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
      if (!mounted || id != revision || prefs.paged) return;
      if (scroll.hasClients) {
        final render = paragraphAt(current);
        final box = viewport.currentContext?.findRenderObject();
        if (render != null && box != null) {
          final pos = byte == null
              ? null
              : display(current).position(byte - sections[current].start);
          final line = pos == null
              ? (render.size.height - scroll.position.viewportDimension).clamp(
                      0.0,
                      double.infinity,
                    ) *
                    ratio
              : render
                    .getOffsetForCaret(TextPosition(offset: pos), Rect.zero)
                    .dy;
          final offset =
              scroll.offset +
              render.localToGlobal(Offset.zero, ancestor: box).dy +
              line -
              prefs.vertical;
          scroll.jumpTo(
            offset
                .clamp(
                  scroll.position.minScrollExtent,
                  scroll.position.maxScrollExtent,
                )
                .toDouble(),
          );
        }
      }
      restoring = false;
      record();
    });
  }

  Future<void> showSection(int i, [double ratio = 0, int? byte]) async {
    if (i < 0 || i >= sections.length || changing) return;
    flush();
    changing = true;
    final g = generation;
    try {
      final text = cache[i] ?? await readText(normalized, sections[i]);
      if (!mounted || generation != g) return;
      revision++;
      origin = current = i;
      widget.db.prefer('chapter:' + widget.book.id, sections[i].title);
      error = null;
      cache[i] = text;
      cache.removeWhere((n, _) => (i - n).abs() > 3);
      trimLayouts();
      measured.removeWhere((n, _) => !cache.containsKey(n));
      keys.clear();
      setState(() => body = text);
      restore(ratio, byte);
      prefetch(i);
    } catch (_) {
      if (mounted) setState(() => error = '本节无法读取，请检查文件或编码。');
    } finally {
      changing = false;
    }
  }

  void record() {
    if (restoring ||
        body == null ||
        prefs.paged ||
        !scroll.hasClients ||
        !mounted)
      return;
    final box = viewport.currentContext?.findRenderObject();
    if (box == null) return;
    final pos = scroll.position;
    int? index;
    double best = double.infinity, local = 0;
    RenderParagraph? paragraph;
    for (final i in keys.keys) {
      final r = paragraphAt(i);
      if (r == null) continue;
      final y = r.localToGlobal(Offset.zero, ancestor: box).dy;
      if (!y.isFinite || y + r.size.height <= prefs.vertical || y >= best)
        continue;
      best = y;
      index = i;
      paragraph = r;
      local = prefs.vertical - y;
    }
    if (index == null || paragraph == null) return;
    final i = index;
    final data = cache[i];
    if (data == null) return;
    final at = paragraph
        .getPositionForOffset(
          Offset(0, local.clamp(0.0, paragraph.size.height).toDouble() + 1),
        )
        .offset;
    final byte = sections[i].start + display(i).byte(at);
    final b = widget.book;
    final end =
        i == sections.length - 1 && pos.extentAfter < 1 && pos.extentBefore > 0;
    final progress = end ? 100 : (100 * byte / sections.last.end).floor();
    final changed = i != current;
    if (changed || progress != b.progress) {
      setState(() {
        current = i;
        body = data;
        b.progress = progress;
      });
      if (changed) {
        widget.db.prefer('chapter:' + b.id, sections[i].title);
        prefetch(i);
      }
    }
    visibleByte = byte;
    schedule('utf8:$byte');
  }

  void track(bool idle) {
    if (restoring) return;
    rebasing = idle;
    if (tracking) return;
    tracking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      tracking = false;
      if (!mounted || prefs.paged || restoring || !scroll.hasClients) return;
      record();
      if (rebasing &&
          (current - origin).abs() > 4 &&
          !scroll.position.isScrollingNotifier.value) {
        final r = paragraphAt(current);
        final box = viewport.currentContext?.findRenderObject();
        if (r == null || box == null) return;
        final y = r.localToGlobal(Offset.zero, ancestor: box).dy;
        restoring = true;
        setState(() {
          origin = current;
          revision++;
          keys.clear();
          cache.removeWhere((n, _) => (current - n).abs() > 3);
          trimLayouts();
        });
        final id = revision;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || revision != id || prefs.paged) return;
          if (scroll.hasClients) scroll.jumpTo(prefs.vertical - y);
          restoring = false;
        });
      }
    });
  }

  Widget continuous(TextStyle style) {
    int first = origin, last = origin;
    while (cache.containsKey(first - 1)) {
      first--;
    }
    while (cache.containsKey(last + 1)) {
      last++;
    }
    Widget chapter(int i) => Padding(
      key: ValueKey(i),
      padding: EdgeInsets.fromLTRB(
        prefs.margin,
        prefs.vertical,
        prefs.margin,
        8,
      ),
      child: Text(
        display(i).text,
        textAlign: prefs.alignment,
        key: keys.putIfAbsent(i, () => GlobalKey()),
        style: style,
      ),
    );
    final center = ValueKey(('center', revision));
    return NotificationListener<ScrollNotification>(
      onNotification: (e) {
        if (e is ScrollUpdateNotification || e is ScrollEndNotification)
          track(e is ScrollEndNotification);
        return false;
      },
      child: SizedBox.expand(
        key: viewport,
        child: CustomScrollView(
          key: ValueKey(revision),
          controller: scroll,
          center: center,
          physics: const ClampingScrollPhysics(),
          slivers: [
            if (origin > first)
              SliverList.builder(
                itemCount: origin - first,
                itemBuilder: (_, j) => chapter(origin - j - 1),
              ),
            SliverList.builder(
              key: center,
              itemCount: last - origin + 1,
              itemBuilder: (_, j) => chapter(origin + j),
            ),
          ],
        ),
      ),
    );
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('保存阅读进度失败')));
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
  int page = 0;
  bool changing = false;
  Object? layout;
  int? startByte;
  double startRatio = 0;
  Timer? auto;

  void locate() {
    final at = sections[current].start + display(current).byte(pages[page]);
    visibleByte = at;
    widget.book.progress =
        current == sections.length - 1 && page == pages.length - 1
        ? 100
        : (100 * at / sections.last.end).floor();
    schedule('utf8:$at');
  }

  void commitPage(int d) {
    if (!mounted || changing || body == null || !prefs.paged) return;
    final next = page + d;
    if (next >= 0 && next < pages.length) {
      setState(() => page = next);
      locate();
    } else if (current + d >= 0 && current + d < sections.length) {
      showSection(current + d, d < 0 ? 1 : 0);
    } else {
      auto?.cancel();
    }
  }

  Future<void> turn(int d) async {
    if (!mounted ||
        changing ||
        body == null ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    if (prefs.paged) {
      if (deck.currentState != null) await deck.currentState!.go(d);
      return;
    } else if (scroll.hasClients) {
      final pos = scroll.position;
      final target = (pos.pixels + d * (pos.viewportDimension - 36))
          .clamp(pos.minScrollExtent, pos.maxScrollExtent)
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

  Future<void> customize(String panel) async {
    final saved = visibleByte;
    await prefs.panel(context, panel, () {
      if (panel == "纸张与亮度") {
        if (mounted) setState(() {});
        return;
      }
      if (!mounted) return;
      setState(() {
        layout = null;
        typeset.clear();
        measured.clear();
        startByte = saved;
        if (!prefs.paged && origin != current) {
          origin = current;
          keys.clear();
          revision++;
        }
      });
      if (body != null && !prefs.paged) {
        restore(0, saved);
        prefetch(current);
      }
    }, reading: true);
  }

  Future<void> tools() async {
    auto?.cancel();
    if (!prefs.paged) record();
    final i = current, pos = visibleByte ?? sections[i].start;
    final pageText = display(i);
    final start = pageText.position(pos - sections[i].start);
    final snippet = pageText.text.substring(start).trimLeft().split('\n').first;
    await bookTools(
      context,
      widget.db,
      widget.book,
      'utf8:$pos',
      '${sections[i].title} · ${widget.book.progress}%\n${String.fromCharCodes(snippet.runes.take(24))}',
      (anchor) async {
        final byte = int.parse(anchor.substring(5));
        await showSection(chapterAt(sections, byte), 0, byte);
      },
      (part) async {
        if (i + part >= sections.length) return null;
        if (part == 0) return pageText.text.substring(start);
        return DisplayText(
          await readText(normalized, sections[i + part]),
          clean: clean,
          indent: false,
          gap: false,
        ).text;
      },
      options: options,
    );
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
    final style = prefs.style;
    Widget child;
    if (prefs.paged) {
      final width = box.maxWidth - 2 * prefs.margin;
      final scale = MediaQuery.textScalerOf(ctx);
      final sizes = (
        width,
        box.maxHeight,
        style.fontFamily,
        style.fontSize,
        style.height,
        style.letterSpacing,
        style.fontWeight,
        prefs.indent,
        prefs.gap,
        prefs.justify,
        prefs.vertical,
        scale,
      );
      if (metrics != sizes) {
        measured.clear();
        metrics = sizes;
      }
      List<int> starts(int i) => measured.putIfAbsent(
        i,
        () => paginate(
          display(i).text,
          style,
          width,
          box.maxHeight - 2 * prefs.vertical,
          scale,
          align: prefs.alignment,
        ),
      );
      final key = (revision, sizes);
      if (layout != key) {
        layout = key;
        pages = starts(current);
        final at = startByte ?? visibleByte;
        final offset = at == null
            ? (display(current).text.length * startRatio).round()
            : display(current).position(at - sections[current].start);
        page = pages
            .lastIndexWhere((p) => p <= offset)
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
      Widget? paper(int delta) {
        int i = current, p = page + delta;
        if (p < 0 || p >= pages.length) {
          i += delta;
          if (!cache.containsKey(i)) return null;
          p = delta > 0 ? 0 : starts(i).length - 1;
        }
        final offsets = starts(i);
        final data = display(i).text;
        return RepaintBoundary(
          key: ValueKey((i, p, sizes)),
          child: Container(
            color: prefs.paper,
            padding: EdgeInsets.symmetric(
              horizontal: prefs.margin,
              vertical: prefs.vertical,
            ),
            alignment: Alignment.topLeft,
            child: Text(
              data.substring(
                offsets[p],
                p + 1 < offsets.length ? offsets[p + 1] : null,
              ),
              style: style,
              textAlign: prefs.alignment,
              overflow: TextOverflow.clip,
            ),
          ),
        );
      }

      child = PaperPages(
        key: deck,
        page: paper(0)!,
        next: paper(1),
        previous: paper(-1),
        mode: prefs.mode,
        commit: commitPage,
      );
    } else {
      child = continuous(style);
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        final n = prefs.tap(d.localPosition.dx / box.maxWidth);
        if (n == 2) return;
        if (n == 0) {
          setState(() => controls = !controls);
        } else {
          turn(n);
        }
      },
      child: SizedBox.expand(child: child),
    );
  }

  Future<void> contents() async {
    final index = await showGeneralDialog<int>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭目录',
      barrierColor: Colors.black26,
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      pageBuilder: (_, __, ___) => Theme(
        data: paperTheme(prefs.theme >= 3),
        child: ChapterDrawer(widget.book.title, sections, current),
      ),
      transitionBuilder: (_, animation, __, child) => SlideTransition(
        position: Tween(begin: const Offset(-1, 0), end: Offset.zero).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        ),
        child: child,
      ),
    );
    if (index != null && mounted) showSection(index);
  }

  Widget menu(BuildContext ctx) {
    final night = prefs.theme >= 3;

    final fg = night ? const Color(0xffccd2cc) : const Color(0xff192724);
    void hide() => setState(() => controls = false);
    Widget tool(String label, IconData icon, VoidCallback action) => Expanded(
      child: InkWell(
        onTap: () {
          hide();
          action();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22),
              const SizedBox(height: 7),
              Text(label, style: TextStyle(fontSize: 13, color: fg)),
            ],
          ),
        ),
      ),
    );
    return Theme(
      data: paperTheme(night),
      child: IconTheme(
        data: IconThemeData(color: fg),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      prefs.paper,
                      prefs.paper,
                      prefs.paper.withValues(alpha: 0),
                    ],
                    stops: const [0, .79, 1],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ReaderBar(
                    title: widget.book.title,
                    onBack: () => Navigator.pop(ctx),
                    actions: [
                      IconButton(
                        tooltip: '全文搜索',
                        onPressed: () {
                          hide();
                          search();
                        },
                        icon: const Icon(f.FLucideIcons.search),
                      ),
                      IconButton(
                        tooltip: '自动翻页',
                        onPressed: () => autoTurn(),
                        icon: Icon(
                          auto?.isActive == true
                              ? f.FLucideIcons.pause
                              : f.FLucideIcons.play,
                          size: 19,
                        ),
                      ),
                      IconButton(
                        tooltip: '书签、朗读与分章',
                        onPressed: () {
                          hide();
                          tools();
                        },
                        icon: const Icon(f.FLucideIcons.ellipsis),
                      ),
                    ],
                  ),
                ),
              ),
              Flexible(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: Frost(
                      radius: 30,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(9, 18, 9, 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      sections[current].title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${widget.book.progress}%',
                                    style: TextStyle(
                                      color: night
                                          ? const Color(0xff96dbbc)
                                          : const Color(0xff13654f),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              children: [
                                IconButton(
                                  onPressed: current > 0
                                      ? () => showSection(current - 1)
                                      : null,
                                  tooltip: '上一章',
                                  icon: const Icon(Icons.chevron_left),
                                ),
                                Expanded(
                                  child: BookSlider(widget.book.progress, (
                                    percent,
                                  ) {
                                    final target =
                                        (sections.last.end * percent / 100)
                                            .round();
                                    final i = chapterAt(sections, target);
                                    showSection(
                                      i,
                                      0,
                                      target
                                          .clamp(
                                            sections[i].start,
                                            sections[i].end,
                                          )
                                          .toInt(),
                                    );
                                  }),
                                ),
                                IconButton(
                                  onPressed: current + 1 < sections.length
                                      ? () => showSection(current + 1)
                                      : null,
                                  tooltip: '下一章',
                                  icon: const Icon(Icons.chevron_right),
                                ),
                              ],
                            ),
                            const Divider(height: 1),
                            Row(
                              children: [
                                tool('目录', f.FLucideIcons.list, contents),
                                tool(
                                  '亮度',
                                  f.FLucideIcons.sun,
                                  () => customize('纸张与亮度'),
                                ),
                                tool(
                                  '排版',
                                  f.FLucideIcons.type,
                                  () => customize('字体与排版'),
                                ),
                                tool(
                                  '翻页',
                                  f.FLucideIcons.bookOpen,
                                  () => customize('翻页与手势'),
                                ),
                                tool(
                                  night ? '日间' : '夜间',
                                  night
                                      ? f.FLucideIcons.sun
                                      : f.FLucideIcons.moon,
                                  () {
                                    if (!night)
                                      widget.db.prefer(
                                        'day',
                                        prefs.theme.toString(),
                                      );
                                    setState(
                                      () => prefs.theme = night
                                          ? int.parse(
                                              widget.db.pref('day', '0'),
                                            )
                                          : 3,
                                    );
                                    prefs.save();
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (format == BookFormat.pdf) return PdfScreen(widget.db, widget.book);
    if (!txt) return EpubScreen(widget.db, widget.book);
    final label = TextStyle(color: prefs.ink.withAlpha(162), fontSize: 12);
    return PopScope(
      canPop: !controls,
      onPopInvokedWithResult: (ok, _) {
        if (!ok) setState(() => controls = false);
      },
      child: Scaffold(
        backgroundColor: prefs.paper,
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (error != null)
                Column(
                  children: [
                    Row(
                      children: [
                        BackButton(color: prefs.ink),
                        TextButton(
                          onPressed: options,
                          child: const Text('调整编码与分章'),
                        ),
                      ],
                    ),
                    Expanded(
                      child: Center(
                        child: Text(error!, style: TextStyle(color: prefs.ink)),
                      ),
                    ),
                  ],
                )
              else if (body == null)
                const Center(child: CircularProgressIndicator())
              else
                ReaderViewport(
                  controls,
                  menu(context),
                  Column(
                    children: [
                      if (prefs.header)
                        Opacity(
                          opacity: controls ? 0 : 1,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    widget.book.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: label,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    sections[current].title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.end,
                                    style: label,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Expanded(child: LayoutBuilder(builder: textView)),
                      if (prefs.footer)
                        Opacity(
                          opacity: controls ? 0 : 1,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  prefs.paged
                                      ? '本章 ' +
                                            (page + 1).toString() +
                                            ' / ' +
                                            pages.length.toString()
                                      : '第 ' + (current + 1).toString() + ' 章',
                                  style: label,
                                ),
                                Text(
                                  '全书 ' + widget.book.progress.toString() + '%',
                                  style: label,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class BookSlider extends StatefulWidget {
  const BookSlider(this.progress, this.jump, {super.key});
  final int progress;
  final ValueChanged<double> jump;
  @override
  State<BookSlider> createState() => _BookSliderState();
}

class _BookSliderState extends State<BookSlider> {
  double? drag;
  @override
  Widget build(BuildContext context) => Slider(
    value: drag ?? widget.progress.clamp(0, 100).toDouble(),
    max: 100,
    semanticFormatterCallback: (v) => '${v.round()}%',
    onChanged: (v) => setState(() => drag = v),
    onChangeEnd: (v) {
      setState(() => drag = null);
      widget.jump(v);
    },
  );
}

class ReaderViewport extends StatelessWidget {
  final bool controls;
  final Widget menu, body;
  const ReaderViewport(this.controls, this.menu, this.body, {super.key});
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      body,
      Positioned.fill(
        child: IgnorePointer(
          ignoring: !controls,
          child: AnimatedOpacity(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 170),
            opacity: controls ? 1 : 0,
            child: menu,
          ),
        ),
      ),
    ],
  );
}
