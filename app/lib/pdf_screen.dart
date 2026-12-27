import 'reader_viewport.dart';
import 'journal.dart';
import 'glass.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import 'library.dart';
import 'appearance.dart';

// Detect the ink bounds in a small opaque BGRA rendering, retaining a gutter.
Rect inkBounds(List<int> pixels, int w, int h) {
  int left = w, right = -1, top = h, bottom = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final k = (y * w + x) * 4;
      if (pixels[k] + pixels[k + 1] + pixels[k + 2] > 699) continue;
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
    }
  }
  if (right - left < w * .12 || bottom - top < h * .12)
    return const Rect.fromLTWH(0, 0, 1, 1);
  return Rect.fromLTRB(
    left / w,
    top / h,
    (right + 1) / w,
    (bottom + 1) / h,
  ).inflate(.018).intersect(const Rect.fromLTWH(0, 0, 1, 1));
}

Offset bounded(Offset p, Rect r, Size size, double z) {
  double axis(double a, double b, double v, double length) {
    final delta = length / (2 * z);
    return b - a <= 2 * delta
        ? (a + b) / 2
        : v.clamp(a + delta, b - delta).toDouble();
  }

  return Offset(
    axis(r.left, r.right, p.dx, size.width),
    axis(r.top, r.bottom, p.dy, size.height),
  );
}

class PdfScreen extends StatefulWidget {
  final Book book;
  final Library db;
  const PdfScreen(this.db, this.book, {super.key});
  @override
  State<PdfScreen> createState() => _PdfState();
}

class _PdfState extends State<PdfScreen> with WidgetsBindingObserver {
  final c = PdfViewerController();
  late final prefs = Appearance(widget.db);
  late final initial = math.max(1, int.tryParse(widget.book.anchor) ?? 1);
  late int page = initial;
  late final key = 'pdf:${widget.book.id}';
  late bool single = widget.db.pref('pdfMode', '0') == '1';
  bool ready = false, controls = false;
  Timer? timer;
  int sequence = 0;
  final outlines = <({PdfOutlineNode node, int depth})>[];
  Rect get rect => c.layout.pageLayouts[page - 1];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    prefs.bind((d) async {
      if (ready && ModalRoute.of(context)?.isCurrent == true) jump(page + d);
    });
    c.addListener(changed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) save();
  }

  void changed() {
    if (!ready || !mounted || !c.isReady) return;
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 240), save);
  }

  void save() {
    if (!ready || !c.isReady) return;
    final r = rect;
    final p = c.centerPosition - r.topLeft;
    widget.db.prefer(
      key,
      jsonEncode([
        page,
        p.dx / r.width,
        p.dy / r.height,
        c.currentZoom * r.width / c.viewSize.width,
      ]),
    );
    widget.book.progress = (100 * page / c.pageCount).floor();
    widget.db.mark(widget.book, '$page');
  }

  @override
  void dispose() {
    timer?.cancel();
    save();
    ready = false;
    c.removeListener(changed);
    prefs.release();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void loaded(PdfDocument doc, PdfViewerController controller) async {
    if (!mounted) return;
    page = initial.clamp(1, c.pageCount).toInt();
    final state = jsonDecode(widget.db.pref(key, '[]')) as List;
    if (state.length == 4 && state.first == page) {
      final r = rect;
      move(
        Offset(r.left + r.width * state[1], r.top + r.height * state[2]),
        state[3] * c.viewSize.width / r.width,
      );
    } else if (single) {
      fit();
    }
    setState(() => ready = true);
    changed();
    try {
      final nodes = await doc.loadOutline();
      void visit(List<PdfOutlineNode> list, int depth) {
        for (final n in list) {
          outlines.add((node: n, depth: depth));
          visit(n.children, depth + 1);
        }
      }

      if (mounted) {
        outlines.clear();
        visit(nodes, 0);
      }
    } catch (_) {}
  }

  double full(Rect r, Size s) =>
      math.min(s.width / r.width, s.height / r.height);
  Matrix4 restrict(
    Matrix4 m,
    Size size,
    PdfPageLayout layout,
    PdfViewerController? controller,
  ) {
    if (controller == null ||
        !controller.isReady ||
        page > layout.pageLayouts.length)
      return m;
    final r = layout.pageLayouts[page - 1];
    final z = math.max(m.zoom, full(r, size));
    return controller.calcMatrixFor(
      bounded(m.calcPosition(size), r, size, z),
      zoom: z,
      viewSize: size,
    );
  }

  void move(Offset p, double z) {
    c.goTo(
      c.calcMatrixFor(p, zoom: z.clamp(c.minScale, c.maxScale).toDouble()),
      duration: Duration.zero,
    );
  }

  void fit() {
    final r = rect;
    final z = single ? full(r, c.viewSize) : c.viewSize.width / r.width;
    move(
      single
          ? r.center
          : Offset(r.center.dx, r.top + c.viewSize.height / (2 * z)),
      z,
    );
  }

  void jump(int number) {
    if (!ready || number < 1 || number > c.pageCount) return;
    sequence++;
    setState(() => page = number);
    fit();
    changed();
  }

  Future<void> crop() async {
    final token = ++sequence;
    final p = c.pages[page - 1];
    final scale = 384 / math.max(p.width, p.height);
    try {
      final image = await p.render(
        fullWidth: p.width * scale,
        fullHeight: p.height * scale,
        backgroundColor: 0xffffffff,
      );
      if (image == null) return;
      try {
        if (!mounted || token != sequence || !c.isReady) return;
        final ink = inkBounds(image.pixels, image.width, image.height);
        final r = rect;
        final z = c.viewSize.width / (r.width * ink.width);
        move(
          Offset(
            r.left + ink.center.dx * r.width,
            r.top + ink.top * r.height + c.viewSize.height / (2 * z),
          ),
          z,
        );
      } finally {
        image.dispose();
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('本页无法自动裁边')));
    }
  }

  Future<void> contents() async {
    final count = c.pageCount;
    final grid = ScrollController(
      initialScrollOffset: ((page - 1) ~/ 3) * 174.0,
    );
    final chosen = await qiyeSheet<int>(
      context: context,
      title: '页面与目录',
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * .72,
        child: DefaultTabController(
          length: 2,
          child: Column(
            children: [
              const TabBar(
                tabs: [
                  Tab(text: '缩略图'),
                  Tab(text: '目录'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    GridView.builder(
                      controller: grid,
                      itemCount: count,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisExtent: 174,
                          ),
                      itemBuilder: (_, i) => InkWell(
                        onTap: () => Navigator.pop(ctx, i + 1),
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: Column(
                            children: [
                              Expanded(
                                child: PdfPageView(
                                  document: c.document,
                                  pageNumber: i + 1,
                                ),
                              ),
                              Text(i + 1 == page ? '第 $page 页' : '${i + 1}'),
                            ],
                          ),
                        ),
                      ),
                    ),
                    outlines.isEmpty
                        ? const Center(child: Text('本书没有内嵌目录'))
                        : ListView.builder(
                            itemCount: outlines.length,
                            itemBuilder: (_, i) {
                              final e = outlines[i], n = e.node;
                              return ListTile(
                                contentPadding: EdgeInsets.only(
                                  left: 16 + 14.0 * e.depth.clamp(0, 6),
                                ),
                                title: Text(n.title),
                                onTap: n.dest == null
                                    ? null
                                    : () => Navigator.pop(
                                        ctx,
                                        n.dest!.pageNumber,
                                      ),
                              );
                            },
                          ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && chosen != null) jump(chosen);
  }

  @override
  Widget build(BuildContext context) {
    Widget viewer = PdfViewer.file(
      widget.db.file(widget.book).path,
      controller: c,
      initialPageNumber: initial,
      params: PdfViewerParams(
        onViewerReady: loaded,
        onGeneralTap: (_, controller, d) {
          if (d.type != PdfViewerGeneralTapType.tap) return false;
          final x = d.localPosition.dx / controller.viewSize.width;
          if (x < .33 || x > .67) return false;
          setState(() => controls = true);
          return true;
        },
        normalizeMatrix: single ? restrict : null,
        onPageChanged: (n) {
          if (ready && mounted && !single && n != null && page != n) {
            sequence++;
            setState(() => page = n);
            changed();
          }
        },
      ),
    );
    return PopScope(
      canPop: !controls,
      onPopInvokedWithResult: (ok, _) {
        if (!ok && controls) setState(() => controls = false);
      },
      child: Scaffold(
        body: ReaderViewport(
          controls,
          Stack(
            children: [
              Align(
                alignment: Alignment.topCenter,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                    child: ReaderBar(
                      title: widget.book.title,
                      actions: [
                        IconButton(
                          tooltip: '书签与朗读',
                          icon: const Icon(Icons.bookmarks_outlined),
                          onPressed: !ready
                              ? null
                              : () {
                                  final first = page;
                                  bookTools(
                                    context,
                                    widget.db,
                                    widget.book,
                                    '$page',
                                    '第 $page 页',
                                    (v) async {
                                      jump(int.parse(v));
                                    },
                                    (part) async {
                                      if (first + part > c.pageCount)
                                        return null;
                                      return (await c.pages[first + part - 1]
                                                  .loadText())
                                              ?.fullText ??
                                          '';
                                    },
                                  );
                                },
                        ),
                        IconButton(
                          onPressed: ready ? contents : null,
                          tooltip: '缩略图与目录',
                          icon: const Icon(Icons.grid_view),
                        ),
                        IconButton(
                          onPressed: ready
                              ? () {
                                  setState(() => single = !single);
                                  widget.db.prefer(
                                    'pdfMode',
                                    single ? '1' : '0',
                                  );
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (mounted && ready) fit();
                                  });
                                }
                              : null,
                          tooltip: single ? '切换连续' : '切换单页',
                          icon: Icon(
                            single
                                ? Icons.looks_one_outlined
                                : Icons.view_agenda_outlined,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (ready)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                    top: false,
                    minimum: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                    child: Frost(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              IconButton(
                                onPressed: page > 1
                                    ? () => jump(page - 1)
                                    : null,
                                icon: const Icon(Icons.chevron_left),
                              ),
                              Expanded(
                                child: Slider(
                                  value: page.toDouble(),
                                  min: 1,
                                  max: math.max(2, c.pageCount).toDouble(),
                                  onChanged: c.pageCount == 1
                                      ? null
                                      : (v) => jump(v.round()),
                                ),
                              ),
                              Text('$page / ${c.pageCount}'),
                              IconButton(
                                onPressed: page < c.pageCount
                                    ? () => jump(page + 1)
                                    : null,
                                icon: const Icon(Icons.chevron_right),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              IconButton(
                                tooltip: '缩小',
                                onPressed: () => move(
                                  c.centerPosition,
                                  c.currentZoom / 1.25,
                                ),
                                icon: const Icon(Icons.remove),
                              ),
                              TextButton(
                                onPressed: fit,
                                child: Text(single ? '整页' : '适宽'),
                              ),
                              TextButton(
                                onPressed: crop,
                                child: const Text('本页裁边'),
                              ),
                              IconButton(
                                tooltip: '放大',
                                onPressed: () => move(
                                  c.centerPosition,
                                  c.currentZoom * 1.25,
                                ),
                                icon: const Icon(Icons.add),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          SafeArea(
            child: ColoredBox(
              color: const Color(0xff303332),
              child: ClipRect(
                clipper: single && ready ? _Sheet(c, page) : null,
                child: viewer,
              ),
            ),
          ),
          onDismiss: () => setState(() => controls = false),
        ),
      ),
    );
  }
}

class _Sheet extends CustomClipper<Rect> {
  final PdfViewerController c;
  final int page;
  _Sheet(this.c, this.page) : super(reclip: c);
  @override
  Rect getClip(Size size) => c.isReady
      ? MatrixUtils.transformRect(c.value, c.layout.pageLayouts[page - 1])
      : Offset.zero & size;
  @override
  bool shouldReclip(_Sheet old) => page != old.page || c != old.c;
}
