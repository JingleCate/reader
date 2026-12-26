import 'qiye_icon.dart';
import 'journal.dart';
import 'glass.dart';

import 'dart:math' as math;

import 'package:forui/forui.dart' as f;

import 'folders.dart';
import 'main.dart' show themeMode;
import 'appearance.dart';
import 'update.dart';
import 'epub_doc.dart' show coverImage;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'library.dart';
import 'content.dart';
import 'reading.dart';
import 'reader_sync.dart';

const files = MethodChannel('qiye/files');
const inks = [
  Color(0xff21544b),
  Color(0xff954d36),
  Color(0xff35536d),
  Color(0xff5a4967),
  Color(0xff686036),
];
Color ink(Book b) =>
    inks[int.parse(b.id.substring(0, 2), radix: 16) % inks.length];

class _Mountains extends CustomPainter {
  final int seed;
  _Mountains(this.seed);
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 110, size.height / 158);
    final brush = Paint()..color = const Color(0xfffce0a4);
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
  bool shouldRepaint(_Mountains old) => old.seed != seed;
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
            painter: _Mountains(int.parse(b.id.substring(0, 2), radix: 16)),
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
  String query = '', group = '全部';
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
    if (b.format == BookFormat.epub) {
      try {
        b.cover = await coverImage(db.file(b).path);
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

  int imported = 0, total = 0;
  String? category;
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
        root = '';
        group = filter = '全部';
        category = null;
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

  List<String> get categories =>
      db.books
          .map((b) => b.category)
          .where((s) => s.isNotEmpty)
          .toSet()
          .toList()
        ..sort();

  Future<void> setCategory(List<Book> rows) async {
    var name = await choose('设置分组', [
      '新建分组',
      '未分组',
      ...categories,
    ], current: rows.first.category.isEmpty ? '未分组' : rows.first.category);
    if (name == null || !mounted) return;
    if (name == '新建分组') {
      var value = '';
      name = await showDialog<String>(
        barrierColor: qiyeBarrier,
        context: context,
        builder: (ctx) => QiyeDialog(
          title: const Text('新建分组'),
          content: TextField(
            autofocus: true,
            maxLength: 24,
            onChanged: (v) => value = v,
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, value),
              child: const Text('保存'),
            ),
          ],
        ),
      );
      if (name == null || !mounted) return;
      name = name.trim();
      if (name.isEmpty || ['新建分组', '未分组', '全部分组'].contains(name)) {
        toast('请使用其他分组名');
        return;
      }
    }
    db.organize(rows, category: name == '未分组' ? '' : name);
    selected.clear();
    category = null;
    refresh();
  }

  Future<void> moveBooks(List<Book> rows) async {
    const create = '/新建文件夹';
    var target = await choose(
      '移动到文件夹',
      [create, ...destinations()],
      path: true,
      current: rows.first.group,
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
    if (!selected.add(b)) selected.remove(b);
  });
  Future<void> manage(String action) async {
    final rows = selected.toList();
    if (rows.isEmpty) return;
    if (action == '分组') return setCategory(rows);
    if (action == '文件夹') return moveBooks(rows);
    if (action == '移除文件' || action == '移出书架') {
      final deleteCopy = action == '移除文件';
      final yes = await showDialog<bool>(
        barrierColor: qiyeBarrier,
        context: context,
        builder: (ctx) => QiyeDialog(
          title: Text(
            deleteCopy
                ? '移除 ${rows.length} 本书的引用或副本？'
                : '将 ${rows.length} 本书移出书架？',
          ),
          content: Text(
            deleteCopy
                ? '清空阅读进度，删除应用内副本或解除引用。外部原文件不受影响。'
                : '清空阅读进度，保留文件、书签和笔记。可在“已移除”中恢复书籍。',
          ),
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
        if (deleteCopy) {
          await db.removeCopies(rows);
        } else {
          db.organize(rows, hide: true);
        }
      } catch (_) {
        toast('部分副本未能删除');
      }
    } else {
      db.organize(rows);
    }
    selected.clear();
    group = '全部';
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
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Frost(child: BackButton()),
                          Frost(
                            child: TextButton.icon(
                              onPressed: () async {
                                await editBook(b);
                                if (ctx.mounted) redraw(() {});
                              },
                              icon: const Icon(Icons.edit_outlined, size: 17),
                              label: const Text('编辑'),
                            ),
                          ),
                        ],
                      ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          children: [
                            Center(
                              child: SizedBox(height: 194, child: Cover(b)),
                            ),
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
                                child: Text(
                                  b.author,
                                  textAlign: TextAlign.center,
                                ),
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
                            const SizedBox(height: 24),
                            const Text('简介', style: heading),
                            const SizedBox(height: 10),
                            Text(
                              b.description.isEmpty ? '暂无简介' : b.description,
                              style: const TextStyle(height: 1.75),
                            ),
                            const SizedBox(height: 18),
                            const Divider(),
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(f.FLucideIcons.tags),
                              title: const Text('设置分组'),
                              trailing: const Icon(f.FLucideIcons.chevronRight),
                              subtitle: Text(
                                b.category.isEmpty ? '未分组' : b.category,
                              ),
                              onTap: () => Navigator.pop(ctx, 'category'),
                            ),
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(f.FLucideIcons.folder),
                              title: const Text('移动到文件夹'),
                              trailing: const Icon(f.FLucideIcons.chevronRight),
                              subtitle: Text(displayPath(b.group)),
                              onTap: () => Navigator.pop(ctx, 'move'),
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
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          Frost(
                            child: IconButton(
                              tooltip: '移动到',
                              icon: const Icon(Icons.drive_file_move_outline),
                              onPressed: () => Navigator.pop(ctx, "move"),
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
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;

    if (save == 'category') return setCategory([b]);
    if (save == 'move') return moveBooks([b]);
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
            appBar: AppBar(
              title: const Text('编辑书籍'),
              centerTitle: true,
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
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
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
  late int tab = db.pref('start', '阅读') == '书架' ? 1 : 0;
  String root = '', filter = '全部';
  bool searching = false;
  Color get accent => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xffededee)
      : const Color(0xff202023);
  @override
  void initState() {
    super.initState();
    glassMode.value = db.pref('glass', '自动');
    if (db.pref('start', '阅读') == '上次阅读')
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final b = db.books.where((b) => !b.hidden && b.updated > 0).firstOrNull;
        if (mounted && b != null && db.available(b)) read(b);
      });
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
                    '导入方式' => const Icon(f.FLucideIcons.settings2),
                    '导入书籍' => const Icon(f.FLucideIcons.files),
                    '扫描文件夹' => const Icon(f.FLucideIcons.folderSearch),
                    '新建分组' => const Icon(f.FLucideIcons.plus),
                    '最近阅读' => const Icon(f.FLucideIcons.history),
                    '书名' => const Icon(f.FLucideIcons.type),
                    '格式' => const Icon(f.FLucideIcons.fileText),
                    '已移除' => const Icon(f.FLucideIcons.archive),
                    _ => null,
                  },
            subtitle: v == '引用原文件'
                ? const Text('阅读时加载，请保留原文件')
                : v == '复制到应用内'
                ? const Text('保存独立副本，原文件移动后仍可阅读')
                : v == '导入方式'
                ? Text(db.importMode)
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
  List<String> destinations() => [
    '',
    for (final p in folders.children('')) ...[p, ...folders.children(p)],
  ];
  Future<void> folderEditor([String? old, String? parent]) async {
    try {
      if (old != null) {
        final op = await choose(displayPath(old), ['重命名', '移动文件夹', '解散文件夹']);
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
      var name = old == null ? '' : leaf(old);
      final value = await showDialog<String>(
        barrierColor: qiyeBarrier,
        context: context,
        builder: (ctx) => QiyeDialog(
          title: Text(old == null ? '新建文件夹' : '重命名'),
          content: TextFormField(
            initialValue: name,
            autofocus: true,
            maxLength: 24,
            onChanged: (s) => name = s,
            onFieldSubmitted: (s) => Navigator.pop(ctx, s),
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
        folders.create(parent ?? root, value);
      } else {
        folders.change(old, to: folders.pathFor(parentOf(old), value));
      }
      refresh();
    } on FormatException catch (e) {
      toast(e.message);
    }
  }

  static const heading = TextStyle(fontSize: 18, fontWeight: FontWeight.bold);
  Widget folderGrid(List<Book> books) {
    final paths = folders.children(root);
    if (root.contains(sep)) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                root.isEmpty ? '文件夹' : displayPath(root),
                style: heading,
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
                    final c = const [
                      Color(0xff18725a),
                      Color(0xffa66723),
                      Color(0xff5079aa),
                      Color(0xff75559d),
                    ][i % 4];
                    return Material(
                      color: c.withValues(alpha: dark ? .28 : .11),
                      borderRadius: BorderRadius.circular(13),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => setState(() {
                          root = p;
                          filter = '全部';
                          category = null;
                        }),
                        onLongPress: () => folderEditor(p),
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
    Widget? more,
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
                  const SizedBox(height: 6),
                  Text(
                    progress(b),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: accent),
                  ),
                ],
              ),
            ),
            if (checked) Icon(f.FLucideIcons.check, color: accent) else ?more,
          ],
        ),
      ),
    );
  }

  double get navSpace =>
      MediaQuery.paddingOf(context).bottom +
      96 +
      MediaQuery.textScalerOf(context).scale(16);
  Widget home(List<Book> books) {
    final active = books.where((b) => b.updated > 0).toList()
      ..sort((a, b) => b.updated.compareTo(a.updated));
    final b = active.firstOrNull;
    if (books.isEmpty)
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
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
      );
    return ListView(
      key: const PageStorageKey('home'),
      padding: EdgeInsets.fromLTRB(20, 16, 20, navSpace),
      children: [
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
      barrierColor: qiyeBarrier,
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

  Widget settings() {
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
                        indent: 54,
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
      db.prefer(key, value);
      if (key == 'glass') glassMode.value = value;
      if (key == 'themeName') {
        themeMode.value = ThemeMode.values[values.indexOf(value)];
        db.prefer('theme', themeMode.value.name);
      }
      if (key == 'view') {
        root = '';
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
      if (key == 'glass') {
        final strength = glassStrength(value);
        return item(
          ic,
          label,
          strength == 0 ? '关闭' : '$strength%',
          () => qiyeSheet<void>(
            context: context,
            title: label,
            builder: (ctx) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
              child: GlassStrengthControl((v) => option(key, choices, v)),
            ),
          ),
        );
      }
      return item(ic, label, value, () async {
        final result = await choose(label, choices, current: value);
        if (mounted && result != null && result != value)
          option(key, choices, result);
      });
    }

    return ListView(
      key: const PageStorageKey('settings'),
      padding: EdgeInsets.fromLTRB(18, 16, 18, navSpace),
      children: [
        section(
          label: const Text('外观与启动'),
          children: [
            opt(f.FLucideIcons.palette, '应用外观', 'themeName', [
              '跟随系统',
              '浅色',
              '深色',
            ], db.pref('themeName', '跟随系统')),
            opt(f.FLucideIcons.blend, '液态玻璃', 'glass', [
              '自动',
              '轻量',
              '关闭',
            ], db.pref('glass', '自动')),
            opt(f.FLucideIcons.house, '启动页面', 'start', [
              '阅读',
              '书架',
              '上次阅读',
            ], db.pref('start', '阅读')),
            opt(f.FLucideIcons.layoutGrid, '书架布局', 'view', [
              '三列网格',
              '列表',
            ], grid ? '三列网格' : '列表'),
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
                barrierColor: qiyeBarrier,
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
      if (group == '已移除') {
        group = '全部';
        return;
      }
      if (root.isNotEmpty) {
        root = parentOf(root);
        filter = '全部';
        category = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final editing = selected.isNotEmpty;
    final hidden = group == '已移除';
    final inFolder = !hidden && !searching;
    final books = db.books.where((b) => !b.hidden).toList();
    final folderCount = books
        .where(
          (b) =>
              b.group == root && (category == null || b.category == category),
        )
        .length;
    final list = db.books
        .where(
          (b) =>
              b.hidden == hidden &&
              (!hidden || db.available(b)) &&
              (!inFolder || b.group == root) &&
              (hidden ||
                  searching ||
                  category == null ||
                  b.category == category) &&
              (hidden ||
                  searching ||
                  filter == '全部' ||
                  (filter == '未读' && b.updated == 0) ||
                  (filter == '在读' && b.updated > 0 && b.progress < 100) ||
                  (filter == '已读' && b.progress >= 100)) &&
              (b.title + ' ' + b.author).toLowerCase().contains(query),
        )
        .toList();
    if (sort == '书名') list.sort((a, b) => a.title.compareTo(b.title));
    if (sort == '格式')
      list.sort((a, b) => a.format.index.compareTo(b.format.index));
    if (sort == '最近阅读') list.sort((a, b) => b.updated.compareTo(a.updated));
    final inner =
        tab == 1 && (editing || searching || hidden || root.isNotEmpty);
    void changeTab(int i) {
      if (tab == i) return;
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => tab = i);
    }

    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 190);
    const ratio = 3 / 4;
    final titleHeight =
        (MediaQuery.textScalerOf(context).scale(14) * 1.35).ceilToDouble() * 2;
    Widget tile(Book b) {
      final checked = selected.contains(b);
      void open() {
        if (hidden || editing) {
          toggle(b);
        } else {
          read(b);
        }
      }

      final more = editing || hidden
          ? null
          : IconButton(
              onPressed: () => detail(b),
              tooltip: '书籍详情',
              icon: const Icon(f.FLucideIcons.ellipsis, size: 19),
            );
      if (!grid)
        return bookRow(
          b,
          open: open,
          hold: () => toggle(b),
          checked: checked,
          more: more,
        );
      return InkWell(
        borderRadius: BorderRadius.circular(10),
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
                      top: 6,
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
              height: titleHeight,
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
            SizedBox(
              height: 40,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      status(b),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: accent, fontSize: 12),
                    ),
                  ),
                  ?more,
                ],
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
          appBar: AppBar(
            systemOverlayStyle: colors.brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            toolbarHeight: 68,
            scrolledUnderElevation: 0,
            backgroundColor: Colors.transparent,
            centerTitle: false,
            titleSpacing: inner ? 0 : 20,
            leading: inner
                ? IconButton(
                    onPressed: back,
                    icon: Icon(
                      editing ? f.FLucideIcons.x : f.FLucideIcons.arrowLeft,
                    ),
                  )
                : null,
            title: searching && !editing
                ? TextField(
                    controller: search,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: '搜索书名或作者',
                      border: InputBorder.none,
                    ),
                    onChanged: (v) =>
                        setState(() => query = v.toLowerCase().trim()),
                  )
                : Text(
                    editing
                        ? '已选 ' + selected.length.toString() + ' 本'
                        : tab == 1 && hidden
                        ? '已移除'
                        : tab == 1 && root.isNotEmpty
                        ? leaf(root)
                        : ['阅读', '书架', '设置'][tab],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: inner ? 20 : 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
            actions: editing
                ? [
                    TextButton(
                      onPressed: () => setState(() => selected.addAll(list)),
                      child: const Text('全选'),
                    ),
                  ]
                : [
                    if (tab != 2 && !searching)
                      Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: Frost(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (tab == 1 && !searching) ...[
                                IconButton(
                                  tooltip: '搜索',
                                  onPressed: () =>
                                      setState(() => searching = true),
                                  icon: const Icon(f.FLucideIcons.search),
                                ),
                                IconButton(
                                  tooltip: '排序与管理',
                                  onPressed: () async {
                                    final v = await choose('排序与管理', [
                                      '最近阅读',
                                      '书名',
                                      '格式',
                                      '已移除',
                                    ], current: sort);
                                    if (v == null) return;
                                    if (v == '已移除') {
                                      group = v;
                                    } else {
                                      sort = v;
                                      db.prefer('sort', sort);
                                    }
                                    refresh();
                                  },
                                  icon: const Icon(
                                    f.FLucideIcons.arrowDownWideNarrow,
                                  ),
                                ),
                              ],
                              if (tab != 2 && !searching && !hidden)
                                IconButton(
                                  tooltip: '导入',
                                  icon: const Icon(f.FLucideIcons.plus),
                                  onPressed: busy
                                      ? null
                                      : () async {
                                          final v = await choose(
                                            '添加书籍 · ' + db.importMode,
                                            ['导入书籍', '扫描文件夹', '导入方式'],
                                          );
                                          if (v == '导入方式' && mounted) {
                                            final mode = await choose('导入方式', [
                                              '引用原文件',
                                              '复制到应用内',
                                            ], current: db.importMode);
                                            if (mode != null && mounted) {
                                              db.prefer('storage', mode);
                                              refresh();
                                            }
                                          } else if (v != null && mounted)
                                            await pick(v == '扫描文件夹');
                                        },
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
            bottom: busy
                ? PreferredSize(
                    preferredSize: const Size.fromHeight(4),
                    child: LinearProgressIndicator(
                      value: total > 0 ? imported / total : null,
                    ),
                  )
                : null,
          ),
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
                            if (hidden)
                              ('恢复', f.FLucideIcons.history)
                            else ...[
                              ('分组', f.FLucideIcons.tags),
                              ('文件夹', f.FLucideIcons.folder),
                              ('移出书架', f.FLucideIcons.archive),
                            ],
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
                  minimum: const EdgeInsets.fromLTRB(24, 0, 24, 12),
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
              child: AnimatedSwitcher(
                duration: duration,
                reverseDuration: duration,
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (child, animation) => FadeTransition(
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
                      ? home(books)
                      : tab == 2
                      ? settings()
                      : CustomScrollView(
                          key: PageStorageKey('shelf:$root:$hidden:$searching'),
                          slivers: [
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
                                      if (!hidden && !searching) ...[
                                        folderGrid(books),
                                        if (categories.isNotEmpty ||
                                            category != null)
                                          Align(
                                            alignment: Alignment.centerLeft,
                                            child: TextButton.icon(
                                              icon: const Icon(
                                                f.FLucideIcons.tags,
                                              ),
                                              label: Text(
                                                category == null
                                                    ? '全部分组'
                                                    : category!.isEmpty
                                                    ? '未分组'
                                                    : category!,
                                              ),
                                              onPressed: () async {
                                                final value = await choose(
                                                  '按分组查看',
                                                  [
                                                    '全部分组',
                                                    '未分组',
                                                    ...categories,
                                                  ],
                                                );
                                                if (value != null && mounted)
                                                  setState(
                                                    () => category =
                                                        value == '全部分组'
                                                        ? null
                                                        : value == '未分组'
                                                        ? ''
                                                        : value,
                                                  );
                                              },
                                            ),
                                          ),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: SingleChildScrollView(
                                                scrollDirection:
                                                    Axis.horizontal,
                                                child: Row(
                                                  children: [
                                                    for (final v in [
                                                      '全部',
                                                      '在读',
                                                      '未读',
                                                      '已读',
                                                    ])
                                                      TextButton(
                                                        onPressed: () =>
                                                            setState(
                                                              () => filter = v,
                                                            ),
                                                        style: TextButton.styleFrom(
                                                          minimumSize:
                                                              const Size(
                                                                54,
                                                                38,
                                                              ),
                                                          backgroundColor:
                                                              v == filter
                                                              ? colors.onSurface
                                                              : null,
                                                          foregroundColor:
                                                              v == filter
                                                              ? colors.surface
                                                              : colors
                                                                    .onSurface,
                                                        ),
                                                        child: Text(
                                                          v == '全部'
                                                              ? '全部 $folderCount'
                                                              : v,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: '切换布局',
                                              onPressed: () => setState(() {
                                                grid = !grid;
                                                db.prefer(
                                                  'layout',
                                                  grid ? 'grid' : 'list',
                                                );
                                              }),
                                              icon: Icon(
                                                grid
                                                    ? f.FLucideIcons.list
                                                    : f.FLucideIcons.layoutGrid,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                      if (list.isEmpty)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 48,
                                          ),
                                          child: Center(
                                            child: Text(
                                              searching
                                                  ? '没有匹配的书籍'
                                                  : hidden
                                                  ? '没有移出的书籍'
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
                              padding: EdgeInsets.fromLTRB(20, 6, 20, navSpace),
                              sliver: grid
                                  ? SliverLayoutBuilder(
                                      builder: (_, constraints) {
                                        final count =
                                            constraints.crossAxisExtent < 310
                                            ? 2
                                            : 3;
                                        final width =
                                            (constraints.crossAxisExtent -
                                                13 * (count - 1)) /
                                            count;
                                        return SliverGrid.builder(
                                          itemCount: list.length,
                                          gridDelegate:
                                              SliverGridDelegateWithFixedCrossAxisCount(
                                                crossAxisCount: count,
                                                crossAxisSpacing: 13,
                                                mainAxisSpacing: 12,
                                                mainAxisExtent:
                                                    width / ratio +
                                                    7 +
                                                    titleHeight +
                                                    40 +
                                                    .5,
                                              ),
                                          itemBuilder: (_, i) => tile(list[i]),
                                        );
                                      },
                                    )
                                  : SliverList.builder(
                                      itemCount: list.length,
                                      itemBuilder: (_, i) => tile(list[i]),
                                    ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
