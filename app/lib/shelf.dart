import 'qiye_icon.dart';
import 'journal.dart';
import 'glass.dart';

import 'dart:math' as math;

import 'package:forui/forui.dart' as f;

import 'folders.dart';
import 'main.dart' show themeMode;
import 'appearance.dart';
import 'update.dart';
import 'epub_doc.dart' show coverImage, usableCover;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'library.dart';
import 'content.dart';
import 'reading.dart';
import 'reader_sync.dart';

const folderColors = [
  Color(0xff596474),
  Color(0xff18725a),
  Color(0xffa66723),
  Color(0xff5079aa),
  Color(0xff75559d),
  Color(0xffa64b60),
];
const files = MethodChannel('qiye/files');
const inks = [
  Color(0xff21544b),
  Color(0xff954d36),
  Color(0xff35536d),
  Color(0xff5a4967),
  Color(0xff686036),
  Color(0xff713647),
  Color(0xff294366),
  Color(0xff32666c),
  Color(0xff534633),
];
Color ink(Book b) =>
    inks[int.parse(b.id.substring(0, 2), radix: 16) % inks.length];

class _CoverArt extends CustomPainter {
  final int seed;
  _CoverArt(this.seed);
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 110, size.height / 158);
    final brush = Paint()..color = const Color(0xfffce0a4);
    c.clipRect(const Rect.fromLTWH(0, 0, 110, 158));
    if (seed % 3 == 1) {
      c.drawCircle(const Offset(54, 105), 23, brush);
      brush.color = const Color(0xff162738);
      c.drawRect(const Rect.fromLTWH(0, 107, 110, 51), brush);
      brush
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3;
      for (int j = 0; j < 10; j++) {
        brush.color = j.isEven
            ? const Color(0x99e8ca8b)
            : const Color(0x8879b1b3);
        final x = 53 + math.sin(j * 3.7) * 7;
        c.drawLine(
          Offset(x - 18 + j, 110 + j * 4),
          Offset(x + 18 - j, 110 + j * 4),
          brush,
        );
      }
      c.restore();
      return;
    }
    if (seed % 3 == 2) {
      brush
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1;
      for (int j = 0; j < 16; j++) {
        brush.color = const Color(0xffefd5a5).withValues(alpha: .8 - j * .035);
        c.drawCircle(const Offset(85, 153), 18 + j * 4.6, brush);
        c.drawCircle(const Offset(2, 170), 20 + j * 4.1, brush);
      }
      brush.style = PaintingStyle.fill;
      c.drawCircle(
        const Offset(22, 90),
        6,
        brush..color = const Color(0xffffdfaa),
      );
      c.restore();
      return;
    }
    c.drawCircle(Offset(seed.isEven ? 82 : 28, 88), 14, brush);
    for (int j = 0; j < 4; j++) {
      final line = Path()..moveTo(0, 158);
      for (int k = 0; k <= 11; k++) {
        line.lineTo(
          k * 10,
          96 +
              j * 13 +
              math.sin(k * .6 + j * 3 + seed) * 14 +
              math.cos(k * 1.3 + j) * 4,
        );
      }
      line.lineTo(110, 158);
      line.close();
      brush.color = j.isEven
          ? const Color(0x60e4f5de)
          : const Color(0x66122626);
      c.drawPath(line, brush);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_CoverArt old) => old.seed != seed;
}

class Cover extends StatelessWidget {
  final Book b;
  const Cover(this.b, {super.key});
  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: ink(b),
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(
            painter: _CoverArt(int.parse(b.id.substring(2, 4), radix: 16)),
          ),
          Align(
            alignment: const Alignment(0, -.72),
            child: FractionallySizedBox(
              widthFactor: .91,
              heightFactor: .39,
              child: FittedBox(
                child: SizedBox(
                  width: 102,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        b.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'serif',
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 19,
                          height: 1.28,
                        ),
                      ),
                      if (b.author.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            b.author + '  著',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const Positioned(
            left: 4,
            top: 0,
            bottom: 0,
            child: VerticalDivider(width: 1, color: Colors.white24),
          ),
        ],
      ),
    );
    return AspectRatio(
      aspectRatio: 0.7,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          boxShadow: const [
            BoxShadow(
              color: Color(0x25000000),
              offset: Offset(0, 4),
              blurRadius: 8,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: b.cover.isEmpty
              ? fallback
              : Image.file(
                  File(b.cover),
                  fit: BoxFit.cover,
                  cacheWidth: 360,
                  errorBuilder: (_, e, s) => fallback,
                ),
        ),
      ),
    );
  }
}

class Bookshelf extends StatefulWidget {
  final Library db;
  const Bookshelf(this.db, {super.key});
  @override
  State<Bookshelf> createState() => _ShelfState();
}

class _ShelfState extends State<Bookshelf> {
  Library get db => widget.db;
  String query = '';
  final selected = <Book>{};
  late bool grid = db.pref('layout', 'grid') == 'grid';
  late String sort = db.pref('sort', '最近阅读');
  bool busy = false;
  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void toast(String message) {
    if (mounted)
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 2),
          ),
        );
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  Future<({String name, String author})> identify(
    Book b,
    String opening, {
    bool initial = false,
  }) async {
    final filename = b.originalName.isEmpty ? b.title : b.originalName;
    if (b.format == BookFormat.epub) {
      try {
        final info = await epubInfo(db.file(b).path);
        if (initial) b.description = info.summary;
        return identifyBook(filename, title: info.title, creator: info.author);
      } catch (_) {}
    }
    return identifyBook(filename, opening: opening);
  }

  Future<void> ingest(Book b, String opening) async {
    final info = await identify(b, opening, initial: true);
    b.title = info.name;
    b.author = info.author;
    db.edit(b);
    await extractCover(b);
  }

  Future<void> extractCover(Book b) async {
    if (b.format == BookFormat.epub) {
      try {
        b.cover = await coverImage(db.file(b).path);
        if (b.cover.isNotEmpty) {
          final image = FileImage(File(b.cover));
          await ResizeImage(image, width: 360).evict();
          await ResizeImage(image, width: 32).evict();
        }
        db.edit(b);
      } catch (_) {}
    }
    if (b.format != BookFormat.txt && b.cover.isEmpty) {
      try {
        b.cover =
            await files.invokeMethod<String>('cover', db.file(b).path) ?? '';
        db.edit(b);
      } catch (_) {}
    }
  }

  Future<void> repairCovers() async {
    for (final b in db.books.toList()) {
      if (!mounted) return;
      if (b.hidden || b.format != BookFormat.epub || db.source(b) != null)
        continue;
      if (await usableCover(b.cover)) continue;
      if (!mounted) return;
      await extractCover(b);
      if (b.cover.isNotEmpty) refresh();
    }
  }

  int imported = 0, total = 0;
  Future<void> pick(bool folder) async {
    if (busy) return;
    final link = db.importMode == '引用原文件';
    setState(() {
      busy = true;
      imported = total = 0;
    });
    try {
      final rows = await files.invokeListMethod<dynamic>(
        folder ? 'folder' : 'documents',
      );
      if (rows == null || !mounted) return;
      if (rows.isEmpty) {
        toast('没有找到 TXT、EPUB 或 PDF');
        return;
      }
      final report = await db.importDocuments(
        rows,
        reference: link,
        metadata: ingest,
        progress: (n, count) {
          if (mounted && (n == 1 || n == count || n % 10 == 0))
            setState(() {
              imported = n;
              total = count;
            });
        },
      );
      if (!mounted) return;
      if (report.added + report.existing > 0) {
        if (report.existing > 0) await repairCovers();
        root = '';

        query = '';
        search.clear();
        if (tab == 0) tab = 1;
      }
      if (report.failures.isEmpty) {
        toast(report.summary);
      } else {
        await showDialog<void>(
          barrierColor: qiyeBarrier,
          context: context,
          builder: (ctx) => QiyeDialog(
            title: const Text('导入结果'),
            content: SizedBox(
              width: 360,
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: report.failures.length + 1,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(i == 0 ? report.summary : report.failures[i - 1]),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('完成'),
              ),
            ],
          ),
        );
      }
    } on PlatformException catch (e) {
      toast(e.code == 'picker' ? '无法打开文件选择器' : '无法访问所选位置，请重新授权');
    } finally {
      busy = false;
      total = 0;
      refresh();
    }
  }

  Future<void> read(Book b) async {
    if (busy) return;
    if (selected.isNotEmpty) {
      toggle(b);
      return;
    }
    setState(() => busy = true);
    try {
      await db.prepare(b);
      if (b.format == BookFormat.epub && !await usableCover(b.cover))
        await extractCover(b);
    } catch (e) {
      busy = false;
      refresh();
      if (!mounted) return;
      final again = await showDialog<bool>(
        barrierColor: qiyeBarrier,
        context: context,
        builder: (ctx) => QiyeDialog(
          title: const Text('无法打开书籍'),
          content: Text(
            e is FormatException
                ? e.message
                : '请检查原文件、访问权限和可用空间。重新导入相同内容可以找回进度。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('重新导入'),
            ),
          ],
        ),
      );
      if (again == true && mounted) await pick(false);
      return;
    }
    try {
      if (!mounted) return;
      final route = MaterialPageRoute<void>(
        builder: (_) => TimedReading(db, b, Reading(db, b)),
      );
      await Navigator.push(context, route);
      await route.completed;
    } finally {
      await db.clearSession(b);
      busy = false;
      refresh();
    }
  }

  Future<void> moveBooks(List<Book> rows) async {
    const create = '/新建文件夹';
    final tree = folders;
    final closed = <String>{};
    final current = rows.map((b) => b.group).toSet();
    var target = await qiyeSheet<String>(
      context: context,
      title: '移动到文件夹',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Widget node(String p, int level) {
            final children = tree.children(p);
            final active = current.length == 1 && current.contains(p);
            final open = !closed.contains(p);
            return Column(
              children: [
                Material(
                  color: active
                      ? Theme.of(
                          ctx,
                        ).colorScheme.onSurface.withValues(alpha: .065)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  child: Row(
                    children: [
                      SizedBox(width: level * 23.0),
                      if (children.isNotEmpty)
                        IconButton(
                          tooltip: open ? '收起' : '展开',
                          onPressed: () => update(() {
                            if (!closed.remove(p)) closed.add(p);
                          }),
                          icon: Icon(
                            open
                                ? f.FLucideIcons.chevronDown
                                : f.FLucideIcons.chevronRight,
                            size: 19,
                          ),
                        )
                      else
                        const SizedBox(width: 48),
                      Expanded(
                        child: InkWell(
                          onTap: () => Navigator.pop(ctx, p),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            child: Row(
                              children: [
                                Icon(
                                  p.isEmpty
                                      ? f.FLucideIcons.house
                                      : f.FLucideIcons.folder,
                                  color: p.isEmpty
                                      ? null
                                      : folderColors[folders.colorOf(p)],
                                  size: 20,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(p.isEmpty ? '根目录' : leaf(p)),
                                ),
                                if (active)
                                  const Padding(
                                    padding: EdgeInsets.only(right: 16),
                                    child: Icon(f.FLucideIcons.check, size: 19),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (open)
                  for (final c in children) node(c, level + 1),
              ],
            );
          }

          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            children: [
              node('', 0),
              const Divider(),
              TextButton.icon(
                onPressed: () => Navigator.pop(ctx, create),
                icon: const Icon(f.FLucideIcons.folderPlus, size: 19),
                label: const Text('新建文件夹'),
              ),
            ],
          );
        },
      ),
    );
    if (target == null || !mounted) return;
    if (target == create) {
      final before = folders.paths.toSet();
      final parent = await choose('新文件夹位置', [
        '',
        ...folders.children(''),
      ], path: true);
      if (parent == null || !mounted) return;
      await folderEditor(null, parent);
      if (!mounted) return;
      target = folders.paths.difference(before).firstOrNull;
      if (target == null) return;
    }
    db.organize(rows, group: target);
    selected.clear();
    refresh();
    toast('已移动到 ${displayPath(target)}');
  }

  void toggle(Book b) => setState(() {
    HapticFeedback.selectionClick();
    if (!selected.add(b)) selected.remove(b);
  });
  Future<void> manage(String action) async {
    final rows = selected.toList();
    if (rows.isEmpty) return;
    if (action == '文件夹') return moveBooks(rows);
    if (action == '详情') {
      setState(selected.clear);
      return detail(rows.single);
    }
    if (action == '移除文件') {
      final yes = await showDialog<bool>(
        barrierColor: qiyeBarrier,
        context: context,
        builder: (ctx) => QiyeDialog(
          title: Text('移除 ${rows.length} 本书？'),
          content: const Text('清除进度和应用内副本，原文件不受影响。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认移除'),
            ),
          ],
        ),
      );
      if (yes != true) return;
      try {
        await db.removeCopies(rows);
      } catch (_) {
        toast('部分副本未能删除');
      }
    }
    selected.clear();

    refresh();
  }

  Future<void> detail(Book b) async {
    final length = db.file(b).stat();
    final colors = Theme.of(context).colorScheme;
    final tint = ink(b);
    final save = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, redraw) => Scaffold(
            body: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.alphaBlend(
                      tint.withValues(alpha: .46),
                      colors.surface,
                    ),
                    colors.surface,
                    colors.surfaceContainerLow,
                  ],
                  stops: const [0, .48, 1],
                ),
              ),
              child: SafeArea(
                child: Stack(
                  children: [
                    ListView(
                      padding: const EdgeInsets.fromLTRB(18, 72, 18, 84),
                      children: [
                        Center(child: SizedBox(height: 194, child: Cover(b))),
                        const SizedBox(height: 18),
                        Text(
                          b.title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (b.author.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(b.author, textAlign: TextAlign.center),
                          ),
                        const SizedBox(height: 22),
                        Material(
                          color: colors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(20),
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  progress(b),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                LinearProgressIndicator(
                                  value: b.progress.clamp(0, 100) / 100,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SelectableText(
                          b.sourceName,
                          textAlign: TextAlign.center,
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 24),
                        const Text('简介', style: heading),
                        const SizedBox(height: 10),
                        Text(
                          b.description.isEmpty ? '暂无简介' : b.description,
                          style: const TextStyle(height: 1.75),
                        ),
                        const SizedBox(height: 18),
                        const Divider(),

                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            '所在文件夹　${displayPath(b.group)}',
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        ),
                        FutureBuilder<FileStat>(
                          future: length,
                          builder: (_, snapshot) => Text(
                            [
                              db.source(b) == null ? '应用内副本' : '引用原文件',
                              b.format.name.toUpperCase(),
                              if (db.source(b) != null)
                                '${(db.source(b)!.size / 1048576).toStringAsFixed(2)} MB'
                              else if (snapshot.hasData &&
                                  snapshot.data!.size >= 0)
                                '${(snapshot.data!.size / 1048576).toStringAsFixed(2)} MB',
                            ].join('   ·   '),
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),

                    Positioned(
                      left: 18,
                      right: 18,
                      top: 8,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Frost(child: BackButton()),
                          Frost(
                            child: TextButton.icon(
                              onPressed: () async {
                                await editBook(b);
                                if (ctx.mounted) redraw(() {});
                              },
                              icon: const Icon(f.FLucideIcons.pencil, size: 17),
                              label: const Text('编辑'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: 12,
                      child: Row(
                        children: [
                          Frost(
                            child: IconButton(
                              tooltip: '移动到',
                              icon: const Icon(f.FLucideIcons.folderInput),
                              onPressed: () async {
                                await moveBooks([b]);
                                if (ctx.mounted) redraw(() {});
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                shape: const StadiumBorder(),
                              ),
                              onPressed: () => Navigator.pop(ctx, "read"),
                              icon: const Icon(f.FLucideIcons.bookOpen),
                              label: Text(b.updated == 0 ? '开始阅读' : '继续阅读'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;

    if (save == 'read') {
      await read(b);
      return;
    }
  }

  Future<void> editBook(Book b) async {
    String name = b.title, author = b.author, desc = b.description;
    XFile? custom;
    int revision = 0;
    bool recognizing = false;

    final edited = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, rebuild) => Scaffold(
            extendBodyBehindAppBar: true,
            appBar: AppBar(
              forceMaterialTransparency: true,
              automaticallyImplyLeading: false,
              leading: const Center(child: Frost(child: BackButton())),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 14),
                  child: Frost(
                    child: TextButton(
                      onPressed: name.isEmpty
                          ? null
                          : () => Navigator.pop(ctx, true),
                      child: const Text('保存'),
                    ),
                  ),
                ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  MediaQuery.viewPaddingOf(ctx).top,
                  20,
                  20,
                ),
                children: [
                  const SizedBox(
                    height: 56,
                    child: Center(child: Text('编辑书籍', style: heading)),
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: SizedBox(
                      height: 134,
                      child: custom == null
                          ? Cover(b)
                          : Image.file(
                              File(custom!.path),
                              cacheWidth: 300,
                              errorBuilder: (_, __, ___) => Cover(b),
                            ),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final f = await openFile(
                        acceptedTypeGroups: [
                          const XTypeGroup(
                            label: '图片',
                            mimeTypes: ['image/*'],
                            extensions: ['jpg', 'jpeg', 'webp', 'png'],
                          ),
                        ],
                      );
                      if (ctx.mounted && f != null) rebuild(() => custom = f);
                    },
                    child: Text(custom == null ? '更换封面' : '已选择图片'),
                  ),

                  TextButton.icon(
                    icon: const Icon(f.FLucideIcons.scanText),
                    label: Text(recognizing ? '正在识别…' : '重新识别书名和作者'),
                    onPressed: recognizing
                        ? null
                        : () async {
                            rebuild(() => recognizing = true);
                            try {
                              await db.prepare(b);
                              final opening = b.format == BookFormat.txt
                                  ? await files.invokeMethod<String>(
                                          'opening',
                                          db.file(b).path,
                                        ) ??
                                        ''
                                  : '';
                              final info = await identify(b, opening);
                              if (!ctx.mounted) return;
                              rebuild(() {
                                revision++;
                                name = info.name;
                                author = info.author;
                              });
                              if (author.isEmpty)
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  const SnackBar(
                                    content: Text('没有找到可靠署名，可手动填写后保存'),
                                  ),
                                );
                            } catch (_) {
                              if (ctx.mounted)
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  const SnackBar(
                                    content: Text('无法读取书籍，请检查原文件'),
                                  ),
                                );
                            } finally {
                              await db.clearSession(b);
                              if (ctx.mounted)
                                rebuild(() => recognizing = false);
                            }
                          },
                  ),
                  for (final entry in {
                    '书名': name,
                    '作者': author,
                    '简介': desc,
                  }.entries) ...[
                    const SizedBox(height: 18),
                    Text(
                      entry.key,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: ValueKey((revision, entry.key)),
                      initialValue: entry.value,
                      minLines: entry.key == '简介' ? 4 : 1,
                      maxLines: entry.key == '简介' ? 8 : 1,
                      decoration: InputDecoration(
                        errorText: entry.key == '书名' && name.isEmpty
                            ? '请输入书名'
                            : null,
                      ),
                      onChanged: (v) {
                        if (entry.key == '书名') {
                          rebuild(() => name = v.trim());
                        } else if (entry.key == '作者') {
                          author = v.trim();
                        } else {
                          desc = v.trim();
                        }
                      },
                    ),
                  ],
                  const SizedBox(height: 20),
                  const Text(
                    '修改仅保存在栖页，不会更改原文件。',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || edited != true || name.isEmpty) return;
    if (custom != null) {
      final dest = File('${db.file(b).path}.cover');
      try {
        await custom!.saveTo(dest.path);
        await FileImage(dest).evict();
        await ResizeImage(FileImage(dest), width: 360).evict();
        await ResizeImage(FileImage(dest), width: 32).evict();
        if (!mounted) return;
        b.cover = dest.path;
      } catch (_) {
        toast('保存封面失败');
        return;
      }
    }
    b.title = name;
    b.author = author;
    b.description = desc;
    db.edit(b);
    refresh();
  }

  String status(Book b) => b.updated == 0
      ? '未读'
      : b.format == BookFormat.pdf
      ? '第 ${b.anchor} 页'
      : b.progress == 0
      ? '刚开始'
      : '${b.progress}%';
  late Folders folders = Folders(db);
  int tab = 0;
  String root = '';
  bool searching = false;
  Color get accent => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xffededee)
      : const Color(0xff202023);
  @override
  void initState() {
    super.initState();
    glassMode.value = db.pref('glass', '自动');
    repairCovers();
  }

  String progress(Book b) {
    final chapter = db.pref('chapter:' + b.id, '');
    return [if (chapter.isNotEmpty) chapter, status(b)].join(' · ');
  }

  Future<String?> choose(
    String title,
    List<String> opts, {
    String? current,
    bool path = false,
  }) => qiyeSheet<String>(
    barrierColor: tab == 2 ? settingsBarrier : qiyeBarrier,
    context: context,
    title: title,
    builder: (ctx) => ListView(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      shrinkWrap: true,
      children: [
        for (final v in opts)
          ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            selected: v == current,
            selectedTileColor: Theme.of(
              ctx,
            ).colorScheme.onSurface.withValues(alpha: .07),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            leading: path
                ? Icon(
                    v == '/新建文件夹'
                        ? f.FLucideIcons.folderPlus
                        : v.isEmpty
                        ? f.FLucideIcons.house
                        : f.FLucideIcons.folder,
                  )
                : switch (v) {
                    '导入书籍' => const Icon(f.FLucideIcons.files),
                    '扫描文件夹' => const Icon(f.FLucideIcons.folderSearch),
                    '最近阅读' => const Icon(f.FLucideIcons.history),
                    '书名' => const Icon(f.FLucideIcons.type),
                    '格式' => const Icon(f.FLucideIcons.fileText),

                    _ => null,
                  },
            subtitle: v == '引用原文件'
                ? const Text('阅读时加载，请保留原文件')
                : v == '复制到应用内'
                ? const Text('保存独立副本，原文件移动后仍可阅读')
                : v == '导入书籍'
                ? const Text('可多选 TXT、EPUB、PDF')
                : v == '扫描文件夹'
                ? const Text('包含子文件夹中的书籍')
                : null,
            title: Text(
              v == '/新建文件夹'
                  ? '新建文件夹'
                  : path
                  ? displayPath(v)
                  : v,
            ),
            trailing: v == current
                ? Icon(f.FLucideIcons.check, color: accent)
                : null,
            onTap: () => Navigator.pop(ctx, v),
          ),
        const SizedBox(height: 24),
      ],
    ),
  );
  Future<void> folderEditor([String? old, String? parent]) async {
    try {
      if (old != null) {
        final op = await choose(displayPath(old), ['名称与颜色', '移动文件夹', '解散文件夹']);
        if (!mounted || op == null) return;
        if (op == '解散文件夹') {
          if (await choose('书籍和子文件夹将上移一级，原文件不变', ['确认解散', '取消']) == '确认解散') {
            folders.change(old);
            refresh();
          }
          return;
        }
        if (op == '移动文件夹') {
          final dest = await choose('选择上级文件夹', [
            '书架根目录',
            if (folders.children(old).isEmpty)
              ...folders.children('').where((e) => e != old),
          ]);
          if (dest != null) {
            folders.change(
              old,
              to: folders.pathFor(dest == '书架根目录' ? '' : dest, leaf(old)),
            );
            refresh();
          }
          return;
        }
      }
      var color = old == null ? 0 : folders.colorOf(old);
      var name = old == null ? '' : leaf(old);
      final value = await showDialog<String>(
        barrierColor: qiyeBarrier,
        context: context,
        builder: (ctx) => QiyeDialog(
          title: Text(old == null ? '新建文件夹' : '名称与颜色'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: name,
                autofocus: true,
                maxLength: 24,
                onChanged: (s) => name = s,
                onFieldSubmitted: (s) => Navigator.pop(ctx, s),
              ),
              StatefulBuilder(
                builder: (ctx, update) => Wrap(
                  children: [
                    for (final (i, c) in folderColors.indexed)
                      IconButton(
                        tooltip: const ['默认', '松绿', '琥珀', '海蓝', '藤紫', '玫红'][i],
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          update(() => color = i);
                        },
                        icon: CircleAvatar(
                          backgroundColor: c,
                          radius: 14,
                          child: i == color
                              ? const Icon(
                                  f.FLucideIcons.check,
                                  color: Colors.white,
                                  size: 16,
                                )
                              : null,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, name),
              child: const Text('保存'),
            ),
          ],
        ),
      );
      if (value == null) return;
      if (old == null) {
        folders.create(parent ?? root, value, color: color);
      } else {
        folders.change(
          old,
          to: folders.pathFor(parentOf(old), value),
          color: color,
        );
      }
      refresh();
    } on FormatException catch (e) {
      toast(e.message);
    }
  }

  static const heading = TextStyle(fontSize: 18, fontWeight: FontWeight.bold);
  Widget folderGrid(List<Book> books) {
    final paths = folders.children(root);

    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  for (final p in [
                    '',
                    if (root.contains(sep)) parentOf(root),
                    if (root.isNotEmpty) root,
                  ]) ...[
                    if (p.isNotEmpty)
                      const Icon(
                        f.FLucideIcons.chevronRight,
                        size: 17,
                        color: Colors.grey,
                      ),
                    Flexible(
                      child: GestureDetector(
                        onTap: () => setState(() => root = p),
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            p.isEmpty ? '根目录' : leaf(p),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              color: p == root ? null : Colors.grey,
                              fontWeight: p == root
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (!root.contains(sep))
              TextButton(
                onPressed: () => folderEditor(),
                child: const Text('新建文件夹'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (ctx, box) => Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              for (int i = 0; i < paths.length; i++)
                Builder(
                  builder: (ctx) {
                    final p = paths[i];
                    final c = folderColors[folders.colorOf(p)];
                    final tile = Material(
                      color: c.withValues(alpha: dark ? .28 : .11),
                      borderRadius: BorderRadius.circular(13),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => setState(() {
                          root = p;
                        }),

                        child: Container(
                          width: (box.maxWidth - 12) / 2,
                          constraints: const BoxConstraints(minHeight: 56),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              Icon(
                                f.FLucideIcons.folder,
                                size: 19,
                                color: dark ? Colors.white : c,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  leaf(p),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              Text(
                                books
                                        .where((b) => inside(b.group, p))
                                        .length
                                        .toString() +
                                    ' 本',
                                style: Theme.of(ctx).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                    return _FolderDrag(
                      key: ValueKey(p),
                      path: p,
                      edit: () => folderEditor(p),
                      insert: (source) =>
                          setState(() => folders.reorder(source, p)),
                      child: tile,
                    );
                  },
                ),
            ],
          ),
        ),
        SizedBox(height: paths.isEmpty ? 0 : 14),
      ],
    );
  }

  Widget bookRow(
    Book b, {
    required VoidCallback open,
    VoidCallback? hold,

    bool checked = false,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: open,
      onLongPress: hold,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            SizedBox(width: 57, height: 82, child: Cover(b)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    b.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    b.author.isEmpty ? b.format.name.toUpperCase() : b.author,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (hold == null)
                    Text(
                      progress(b),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: accent),
                    ),
                ],
              ),
            ),
            if (checked) Icon(f.FLucideIcons.check, color: accent),
          ],
        ),
      ),
    );
  }

  Widget _pageTitle(String title) => SizedBox(
    height: 68,
    child: Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
        ),
      ),
    ),
  );

  Widget home(List<Book> books, double navSpace) {
    final active = books.where((b) => b.updated > 0).toList()
      ..sort((a, b) => b.updated.compareTo(a.updated));
    final b = active.firstOrNull;
    if (books.isEmpty)
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(left: 20),
              child: _pageTitle('阅读'),
            ),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, 12, 24, navSpace),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const QiyeIcon(76),
                    const SizedBox(height: 22),
                    const Text('把喜欢的书带到栖页', style: heading),
                    const SizedBox(height: 12),
                    const Text('支持 TXT、EPUB 和 PDF'),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: () => pick(false),
                      child: const Text('导入书籍'),
                    ),
                    TextButton(
                      onPressed: () => pick(true),
                      child: const Text('扫描文件夹'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    return ListView(
      key: const PageStorageKey('home'),
      padding: EdgeInsets.fromLTRB(20, 0, 20, navSpace),
      children: [
        _pageTitle("阅读"),
        const SizedBox(height: 16),
        if (b != null)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              image: b.cover.isEmpty
                  ? null
                  : DecorationImage(
                      image: ResizeImage(FileImage(File(b.cover)), width: 32),
                      fit: BoxFit.cover,
                      opacity: .32,
                      filterQuality: FilterQuality.high,
                      onError: (_, __) {},
                    ),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(Colors.black26, ink(b)),
                  ink(b),
                  Color.alphaBlend(Colors.black54, ink(b)),
                ],
              ),
            ),
            child: DefaultTextStyle(
              style: const TextStyle(color: Colors.white, fontSize: 13),
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: GestureDetector(
                      onTap: () => detail(b),
                      child: Cover(b),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    flex: 7,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          '正在读',
                          style: TextStyle(color: Colors.white70),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          b.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 21,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          progress(b),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 14),
                        LinearProgressIndicator(
                          value: b.progress.clamp(0, 100) / 100,
                          color: const Color(0xffb7f3dd),
                          backgroundColor: Colors.white24,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        const SizedBox(height: 16),
                        Frost(
                          child: TextButton(
                            onPressed: () => read(b),
                            child: const Text('继续阅读   →'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: Text(active.length > 1 ? '最近阅读' : '书架上的书', style: heading),
            ),
            TextButton(
              onPressed: () => setState(() => tab = 1),
              child: const Text('全部  ›'),
            ),
          ],
        ),
        for (final item
            in (active.length > 1 ? active.skip(1) : books.where((e) => e != b))
                .take(10))
          bookRow(item, open: () => read(item)),
        if (books.length == 1 && b != null)
          TextButton(onPressed: () => pick(false), child: const Text('导入更多书籍')),
      ],
    );
  }

  Future<void> backup(bool restore) async {
    if (busy) return;
    final ok = await showDialog<bool>(
      barrierColor: settingsBarrier,
      context: context,
      builder: (ctx) => QiyeDialog(
        title: Text(restore ? '恢复本地备份' : '导出本地备份'),
        content: Text(
          restore
              ? '仅选择自己导出的 .qiye 文件。保留已有书籍的进度和笔记，空书库会同时恢复偏好设置。'
              : '包含书籍、进度、书签笔记、统计与偏好。备份未加密，请保存在私人位置。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('选择位置'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || busy) return;
    setState(() => busy = true);
    final f = File('${db.dir.path}/transfer.qiye');
    try {
      if (!restore) await db.exportTo(f);
      if (await localChannel.invokeMethod<bool>(
                restore ? 'import' : 'export',
                f.path,
              ) !=
              true ||
          !mounted)
        return;
      if (restore) {
        final n = await db.restoreFrom(f);
        Appearance.afterRestore(db);
        if (!mounted) return;
        folders = Folders(db);
        root = '';
        grid = db.pref('layout', 'grid') == 'grid';
        sort = db.pref('sort', '最近阅读');
        glassMode.value = db.pref('glass', '自动');
        themeMode.value = ThemeMode.values.byName(db.pref('theme', 'system'));
        toast('已恢复 $n 本书，已有书籍保留本机记录');
      } else {
        toast('备份已导出');
      }
    } catch (_) {
      toast(restore ? '恢复失败，请检查备份文件与剩余空间' : '导出失败，请检查保存位置和空间');
    } finally {
      try {
        if (await f.exists()) await f.delete();
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }
  }

  Widget settings(double navSpace) {
    final prefs = Appearance(db);
    final colors = Theme.of(context).colorScheme;
    final muted = colors.onSurfaceVariant;
    Widget section({required Widget label, required List<Widget> children}) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 0, 9),
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: muted,
                ),
                child: label,
              ),
            ),
            Material(
              color: colors.surface,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (i, child) in children.indexed) ...[
                    if (i > 0)
                      Divider(
                        indent: label is Text && label.data == '外观和布局'
                            ? 16
                            : 54,
                        height: 1,
                        thickness: .5,
                        color: colors.onSurface.withValues(alpha: .10),
                      ),
                    child,
                  ],
                ],
              ),
            ),
          ],
        );
    Widget item(
      IconData icon,
      String title,
      String value,
      VoidCallback fn, {
      Widget? leading,
    }) => InkWell(
      onTap: fn,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: leading ?? Icon(icon, size: 20, color: muted),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (value.isNotEmpty) ...[
              const SizedBox(width: 6),
              Flexible(
                fit: FlexFit.loose,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 14, color: muted),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 6),
            Icon(
              f.FLucideIcons.chevronRight,
              size: 15,
              color: muted.withValues(alpha: .72),
            ),
          ],
        ),
      ),
    );
    void option(String key, List<String> values, String value) {
      if (db.pref(key, '') != value && key != 'glass')
        HapticFeedback.selectionClick();
      db.prefer(key, value);
      if (key == 'glass') glassMode.value = value;
      if (key == 'themeName') {
        themeMode.value = ThemeMode.values[values.indexOf(value)];
        db.prefer('theme', themeMode.value.name);
      }
      if (key == 'view') {
        grid = value == '三列网格';
        db.prefer('layout', grid ? 'grid' : 'list');
      }
      refresh();
    }

    Widget opt(
      IconData ic,
      String label,
      String key,
      List<String> choices,
      String value,
    ) {
      return item(ic, label, value, () async {
        final result = await choose(label, choices, current: value);
        if (mounted && result != null && result != value)
          option(key, choices, result);
      });
    }

    Widget preferences(
      String label,
      String key,
      List<String> values,
      String current,
    ) {
      final ink = colors.onSurface;
      Widget miniature(bool grid, Color color) {
        Widget block(double width, double height, double alpha) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: color.withValues(alpha: alpha),
            borderRadius: BorderRadius.circular(1.5),
          ),
        );
        return SizedBox(
          width: 36,
          height: 32,
          child: grid
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (int j = 0; j < 2; j++)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          for (int i = 0; i < 3; i++) block(9, 12, .78),
                        ],
                      ),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (int j = 0; j < 2; j++)
                      Row(
                        children: [
                          block(9, 12, .8),
                          const SizedBox(width: 4),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              block(22, 2.5, .75),
                              const SizedBox(height: 3),
                              block(14, 2, .35),
                            ],
                          ),
                        ],
                      ),
                  ],
                ),
        );
      }

      Widget choice(int i) {
        final value = values[i], active = value == current;
        final color = active ? ink : colors.onSurfaceVariant;
        final text = Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: color,
          ),
          textAlign: TextAlign.center,
        );
        final glyph = miniature(i == 0, color);
        return Semantics(
          button: true,
          selected: active,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => option(key, values, value),
            child: AnimatedContainer(
              duration: Duration(
                milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 160,
              ),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                color: ink.withValues(alpha: active ? .075 : .025),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: ink.withValues(alpha: active ? .40 : .08),
                  width: 1,
                ),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              child:
                  MediaQuery.textScalerOf(context).scale(14) < 17 &&
                      MediaQuery.sizeOf(context).width >= 348
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [glyph, const SizedBox(width: 12), text],
                    )
                  : Column(children: [glyph, const SizedBox(height: 6), text]),
            ),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int i = 0; i < values.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: choice(i)),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget themePicker() {
      const values = ['跟随系统', '浅色', '深色'];
      final current = db.pref('themeName', '跟随系统');
      final control = Row(
        children: [
          for (final (i, v) in values.indexed)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => option('themeName', values, v),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      margin: const EdgeInsets.fromLTRB(5, 0, 5, 6),
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          width: 1.4,
                          color: v == current
                              ? colors.onSurface.withValues(alpha: .52)
                              : Colors.transparent,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: Row(
                          children: [
                            for (int j = 0; j < 2; j++)
                              Expanded(
                                child: Builder(
                                  builder: (_) {
                                    final dark = i == 2 || i == 0 && j == 1;
                                    final ink = dark
                                        ? Colors.white
                                        : Colors.black;
                                    return Container(
                                      height: 56,
                                      color: dark
                                          ? const Color(0xff26272b)
                                          : const Color(0xffececf1),
                                      child: ClipRect(
                                        child: LayoutBuilder(
                                          builder: (_, bounds) => OverflowBox(
                                            alignment: j == 0
                                                ? Alignment.centerLeft
                                                : Alignment.centerRight,
                                            minWidth: bounds.maxWidth * 2,
                                            maxWidth: bounds.maxWidth * 2,
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                for (final w in [
                                                  28.0,
                                                  56.0,
                                                  43.0,
                                                ])
                                                  Container(
                                                    margin:
                                                        const EdgeInsets.fromLTRB(
                                                          10,
                                                          3,
                                                          0,
                                                          3,
                                                        ),
                                                    height: w == 28 ? 5 : 3,
                                                    width: w,
                                                    decoration: BoxDecoration(
                                                      color: ink.withValues(
                                                        alpha: w == 28
                                                            ? .85
                                                            : .27,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            4,
                                                          ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      alignment: Alignment.center,
                      height: 22,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          v,
                          style: TextStyle(
                            fontSize: 13,
                            color: v == current ? colors.onSurface : muted,
                            fontWeight: v == current
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
        child: Semantics(label: '应用外观', child: control),
      );
    }

    return ListView(
      key: const PageStorageKey('settings'),
      padding: EdgeInsets.fromLTRB(18, 0, 18, navSpace),
      children: [
        _pageTitle("设置"),
        const SizedBox(height: 16),
        section(
          label: const Text('外观和布局'),
          children: [
            themePicker(),
            preferences('书架布局', 'view', ['三列网格', '列表'], grid ? '三列网格' : '列表'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: GlassStrengthControl(
                (v) => option('glass', [], v),
                compact: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        section(
          label: const Text('阅读偏好'),
          children: [
            for (final e in [
              (
                f.FLucideIcons.type,
                '字体与排版',
                prefs.font + ' · ' + prefs.size.round().toString(),
              ),
              (f.FLucideIcons.sun, '纸张与亮度', Appearance.names[prefs.theme]),
              (f.FLucideIcons.hand, '翻页与手势', prefs.mode),
            ])
              item(e.$1, e.$2, e.$3, () async {
                await prefs.panel(context, e.$2, refresh);
                refresh();
              }),
            opt(f.FLucideIcons.eraser, 'TXT 文本清理', 'cleanup', [
              '智能清理',
              '保留原文',
            ], db.pref('cleanup', '智能清理')),
            opt(
              f.FLucideIcons.listTree,
              'TXT 目录',
              'chapters',
              ['按卷分组', '平铺章节'],
              ['自动识别', '按卷分组'].contains(db.pref('chapters', '自动识别'))
                  ? '按卷分组'
                  : '平铺章节',
            ),
          ],
        ),
        const SizedBox(height: 24),
        section(
          label: const Text('本地数据'),
          children: [
            opt(f.FLucideIcons.files, '书籍导入方式', 'storage', [
              '引用原文件',
              '复制到应用内',
            ], db.importMode),
            item(
              f.FLucideIcons.chartColumn,
              '阅读统计',
              '',
              () => statistics(context, db),
            ),
            item(f.FLucideIcons.fileUp, '导出备份', '', () => backup(false)),
            item(f.FLucideIcons.history, '恢复备份', '', () => backup(true)),
          ],
        ),
        const SizedBox(height: 24),
        section(
          label: const Text('应用'),
          children: [
            item(
              f.FLucideIcons.cloudDownload,
              '应用更新',
              '检查更新',
              () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const UpdateScreen()),
              ),
            ),
            item(
              f.FLucideIcons.info,
              '关于栖页',
              currentVersion,
              () => showDialog<void>(
                barrierColor: settingsBarrier,
                context: context,
                builder: (ctx) => QiyeDialog(
                  title: const Text('关于栖页'),
                  content: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      QiyeIcon(68),
                      SizedBox(height: 12),
                      Text('栖页  $currentVersion'),
                      Text('本地阅读 · TXT、EPUB、PDF'),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () =>
                          showLicensePage(context: ctx, applicationName: '栖页'),
                      child: const Text('开源许可'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('完成'),
                    ),
                  ],
                ),
              ),
              leading: const QiyeIcon(26),
            ),
          ],
        ),
      ],
    );
  }

  void back() {
    setState(() {
      if (selected.isNotEmpty) {
        selected.clear();
        return;
      }
      if (searching) {
        searching = false;
        query = '';
        search.clear();
        return;
      }
      if (root.isNotEmpty) {
        root = parentOf(root);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final editing = selected.isNotEmpty;
    final inFolder = !searching;
    final books = db.books.where((b) => !b.hidden).toList();
    final list = db.books
        .where(
          (b) =>
              !b.hidden &&
              (!inFolder || b.group == root) &&
              (b.title + ' ' + b.author).toLowerCase().contains(query),
        )
        .toList();
    if (sort == '书名') list.sort((a, b) => a.title.compareTo(b.title));
    if (sort == '格式')
      list.sort((a, b) => a.format.index.compareTo(b.format.index));
    if (sort == '最近阅读') list.sort((a, b) => b.updated.compareTo(a.updated));
    final inner = tab == 1 && (editing || searching || root.isNotEmpty);
    void changeTab(int i) {
      if (tab == i) return;
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => tab = i);
    }

    Widget floatingActions() => Positioned(
      top: 10,
      left: 14,
      right: 14,
      child: Row(
        children: [
          if (inner)
            Frost(
              child: IconButton(
                onPressed: back,
                icon: Icon(
                  editing ? f.FLucideIcons.x : f.FLucideIcons.arrowLeft,
                ),
              ),
            ),
          const SizedBox(width: 8),
          if (searching && !editing)
            Expanded(
              child: Frost(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: search,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: '搜索书名或作者',
                      border: InputBorder.none,
                    ),
                    onChanged: (v) =>
                        setState(() => query = v.toLowerCase().trim()),
                  ),
                ),
              ),
            )
          else ...[
            if (editing)
              Flexible(
                child: Frost(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Text(
                      '已选 ${selected.length} 本',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            const Spacer(),
            if (editing)
              Frost(
                child: TextButton(
                  onPressed: () => setState(() => selected.addAll(list)),
                  child: const Text('全选'),
                ),
              )
            else if (tab != 2)
              Frost(
                shadow: false,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (tab == 1) ...[
                      IconButton(
                        tooltip: '搜索',
                        onPressed: () => setState(() => searching = true),
                        icon: const Icon(f.FLucideIcons.search),
                      ),
                      IconButton(
                        tooltip: '书籍排序',
                        onPressed: () async {
                          final v = await choose('书籍排序', [
                            '最近阅读',
                            '书名',
                            '格式',
                          ], current: sort);
                          if (v == null) return;
                          sort = v;
                          db.prefer('sort', sort);
                          refresh();
                        },
                        icon: const Icon(f.FLucideIcons.arrowDownWideNarrow),
                      ),
                    ],

                    IconButton(
                      tooltip: '导入',
                      icon: const Icon(f.FLucideIcons.plus),
                      onPressed: busy
                          ? null
                          : () async {
                              final v = await choose('添加书籍', ['导入书籍', '扫描文件夹']);
                              if (v != null && mounted)
                                await pick(v == '扫描文件夹');
                            },
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );

    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 190);
    const ratio = 3 / 4;
    final titleHeight =
        (MediaQuery.textScalerOf(context).scale(14) * 1.35).ceilToDouble() * 2;
    Widget tile(Book b) {
      final checked = selected.contains(b);
      void open() {
        if (editing) {
          toggle(b);
        } else {
          read(b);
        }
      }

      if (!grid)
        return bookRow(b, open: open, hold: () => toggle(b), checked: checked);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: open,
        onLongPress: () => toggle(b),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: ratio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Cover(b),
                  if (editing)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: AnimatedContainer(
                        duration: duration,
                        width: 23,
                        height: 23,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: checked ? Colors.black : Colors.black26,
                          border: Border.all(color: Colors.white, width: 1.6),
                        ),
                        child: checked
                            ? const Icon(
                                f.FLucideIcons.check,
                                color: Colors.white,
                                size: 15,
                              )
                            : null,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            SizedBox(
              child: Text(
                b.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return PopScope(
      canPop: !inner && !busy,
      onPopInvokedWithResult: (ok, _) {
        if (!ok && !busy) back();
      },
      child: DecoratedBox(
        decoration: BoxDecoration(color: colors.surfaceContainerLow),
        child: Scaffold(
          extendBody: true,
          backgroundColor: Colors.transparent,
          bottomNavigationBar: editing
              ? SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Frost(
                      radius: 24,
                      child: Row(
                        children: [
                          for (final (action, icon) in [
                            ('文件夹', f.FLucideIcons.folder),
                            if (selected.length == 1)
                              ('详情', f.FLucideIcons.ellipsis),
                            ('移除文件', f.FLucideIcons.trash2),
                          ])
                            Expanded(
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: action == '移除文件'
                                      ? colors.error
                                      : colors.onSurface,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 2,
                                  ),
                                ),
                                onPressed: () => manage(action),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(icon, size: 21),
                                    const SizedBox(height: 4),
                                    Text(
                                      action,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                )
              : SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassTabs(
                      const ['阅读', '书架', '设置'],
                      tab,
                      (i) {
                        if (!busy) changeTab(i);
                      },
                      icons: const [
                        f.FLucideIcons.bookOpen,
                        f.FLucideIcons.libraryBig,
                        f.FLucideIcons.settings,
                      ],
                    ),
                  ),
                ),
          body: SafeArea(
            bottom: false,
            child: IgnorePointer(
              ignoring: busy,
              child: Builder(
                builder: (bodyContext) {
                  // Scaffold reports the actual floating bar height when extendBody is enabled.
                  final navSpace =
                      MediaQuery.paddingOf(bodyContext).bottom + 16;
                  return AnnotatedRegion<SystemUiOverlayStyle>(
                    value: colors.brightness == Brightness.dark
                        ? SystemUiOverlayStyle.light
                        : SystemUiOverlayStyle.dark,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedSwitcher(
                          duration: duration,
                          reverseDuration: duration,
                          switchInCurve: Curves.easeOutCubic,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween(
                                    begin: const Offset(0, .018),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: KeyedSubtree(
                            key: ValueKey(tab),
                            child: tab == 0
                                ? home(books, navSpace)
                                : tab == 2
                                ? settings(navSpace)
                                : CustomScrollView(
                                    key: PageStorageKey(
                                      'shelf:$root:$searching',
                                    ),
                                    slivers: [
                                      SliverToBoxAdapter(
                                        child: inner
                                            ? const SizedBox(height: 68)
                                            : Padding(
                                                padding: const EdgeInsets.only(
                                                  left: 20,
                                                ),
                                                child: _pageTitle("书架"),
                                              ),
                                      ),
                                      SliverPadding(
                                        padding: const EdgeInsets.fromLTRB(
                                          20,
                                          14,
                                          20,
                                          10,
                                        ),
                                        sliver: SliverToBoxAdapter(
                                          child: IgnorePointer(
                                            ignoring: editing,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                if (!searching) ...[
                                                  folderGrid(books),
                                                ],
                                                if (list.isEmpty &&
                                                    (searching ||
                                                        folders
                                                            .children(root)
                                                            .isEmpty))
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          vertical: 48,
                                                        ),
                                                    child: Center(
                                                      child: Text(
                                                        searching
                                                            ? '没有匹配的书籍'
                                                            : '这里还没有书籍',
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      SliverPadding(
                                        padding: EdgeInsets.fromLTRB(
                                          20,
                                          6,
                                          20,
                                          navSpace,
                                        ),
                                        sliver: grid
                                            ? SliverLayoutBuilder(
                                                builder: (_, constraints) {
                                                  final count =
                                                      constraints
                                                              .crossAxisExtent <
                                                          310
                                                      ? 2
                                                      : 3;
                                                  final width =
                                                      (constraints
                                                              .crossAxisExtent -
                                                          20 * (count - 1)) /
                                                      count;
                                                  return SliverGrid.builder(
                                                    itemCount: list.length,
                                                    gridDelegate:
                                                        SliverGridDelegateWithFixedCrossAxisCount(
                                                          crossAxisCount: count,
                                                          crossAxisSpacing: 20,
                                                          mainAxisSpacing: 24,
                                                          mainAxisExtent:
                                                              width / ratio +
                                                              7 +
                                                              titleHeight +
                                                              .5,
                                                        ),
                                                    itemBuilder: (_, i) =>
                                                        tile(list[i]),
                                                  );
                                                },
                                              )
                                            : SliverList.builder(
                                                itemCount: list.length,
                                                itemBuilder: (_, i) =>
                                                    tile(list[i]),
                                              ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        if (tab != 2) floatingActions(),
                        if (busy)
                          Positioned(
                            top: 64,
                            left: 0,
                            right: 0,
                            child: LinearProgressIndicator(
                              value: total > 0 ? imported / total : null,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FolderDrag extends StatefulWidget {
  const _FolderDrag({
    super.key,
    required this.path,
    required this.edit,
    required this.insert,
    required this.child,
  });
  final String path;
  final VoidCallback edit;
  final ValueChanged<String> insert;
  final Widget child;
  @override
  State<_FolderDrag> createState() => _FolderDragState();
}

class _FolderDragState extends State<_FolderDrag> {
  Offset movement = Offset.zero;
  bool moved = false;

  @override
  Widget build(BuildContext context) => DragTarget<String>(
    onWillAcceptWithDetails: (d) => parentOf(d.data) == parentOf(widget.path),
    onAcceptWithDetails: (d) {
      if (d.data != widget.path) {
        widget.insert(d.data);
      } else if (!moved) {
        widget.edit();
      }
    },
    builder: (ctx, candidates, _) => LongPressDraggable<String>(
      data: widget.path,
      maxSimultaneousDrags: 1,
      onDragStarted: () {
        movement = Offset.zero;
        moved = false;
      },
      onDragUpdate: (d) {
        movement += d.delta;
        if (movement.distance > 12) moved = true;
      },
      feedback: Material(
        color: Theme.of(context).colorScheme.surface,
        elevation: 5,
        borderRadius: BorderRadius.circular(13),
        child: widget.child,
      ),
      childWhenDragging: Opacity(opacity: .25, child: widget.child),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          border: candidates.any((p) => p != widget.path)
              ? Border.all(
                  color: Theme.of(ctx).colorScheme.onSurface,
                  width: 1.5,
                )
              : null,
        ),
        child: widget.child,
      ),
    ),
  );
}
