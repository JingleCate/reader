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
    c.drawCircle(Offset(seed.isEven ? 76 : 34, 80), 16, brush);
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

  Future<void> ingest(XFile f, {String? nameOverride}) async {
    final previous = db.books.length;
    final b = await db.add(f, nameOverride: nameOverride);
    if (previous < db.books.length) {
      if (b.format == BookFormat.epub) {
        try {
          final info = await epubInfo(db.file(b).path);
          if (b.cover.isEmpty) b.cover = await coverImage(db.file(b).path);
          if (info.title.isNotEmpty) b.title = info.title;
          b.author = info.author;
          b.description = info.summary;
        } catch (_) {}
      } else {
        final info = parseName(b.title);
        b.title = info.name;
        b.author = info.author;
      }
      if (tab == 1 && byFolder) b.group = root;
      db.edit(b);
    }
    if (b.format != BookFormat.txt && b.cover.isEmpty) {
      try {
        b.cover =
            await files.invokeMethod<String>('cover', db.file(b).path) ?? '';
        db.edit(b);
      } catch (_) {}
    }
  }

  Future<void> pick(bool folder) async {
    if (busy) return;
    setState(() => busy = true);
    int ok = 0, errors = 0;
    final before = db.books.length;
    try {
      if (folder) {
        final rows = await files.invokeListMethod<dynamic>('folder');
        if (rows == null) return;
        for (final row in rows) {
          File? tmp;
          try {
            tmp = File((await files.invokeMethod<String>('copy', row['key']))!);
            await ingest(
              XFile(tmp.path, name: row['name']),
              nameOverride: row['name'],
            );
            ok++;
          } catch (_) {
            errors++;
          } finally {
            if (tmp != null && await tmp.exists()) await tmp.delete();
          }
        }
      } else {
        final list = await openFiles(
          acceptedTypeGroups: [
            const XTypeGroup(
              label: '电子书',
              extensions: ['txt', 'epub', 'pdf'],
              mimeTypes: [
                'text/plain',
                'application/epub+zip',
                'application/pdf',
              ],
            ),
          ],
        );
        if (list.isEmpty) return;
        for (final f in list) {
          try {
            await ingest(f);
            ok++;
          } catch (_) {
            errors++;
          }
        }
      }
      group = '全部';
      query = '';
      search.clear();
      if (tab == 0 && ok > 0) tab = 1;
      filter = '全部';
      final added = db.books.length - before;
      toast(
        ok + errors == 0
            ? '没有找到支持的书籍'
            : '新增 $added 本，失败 $errors 本${ok > added ? '，已有 ' + (ok - added).toString() + ' 本' : ''}',
      );
    } catch (_) {
      toast('无法读取所选位置');
    } finally {
      busy = false;
      refresh();
    }
  }

  Future<void> read(Book b) async {
    if (busy) return;
    if (!db.file(b).existsSync()) {
      toast('书籍副本缺失，请重新导入原文件');
      return;
    }
    if (selected.isNotEmpty) {
      toggle(b);
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => Reading(db, b)),
    );
    refresh();
  }

  void toggle(Book b) => setState(() {
    if (!selected.add(b)) selected.remove(b);
  });
  Future<void> manage(String action) async {
    final rows = selected.toList();
    if (rows.isEmpty) return;
    if (action == '移动到') {
      final result = await choose(
        '移动到',
        destinations(),
        path: true,
        current: rows.first.group,
      );
      if (result == null) return;
      db.organize(rows, group: result);
    } else if (action == '删除副本') {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('删除 ${rows.length} 本书的本机副本？'),
          content: const Text('外部原书不受影响。重新导入相同文件可以找回进度。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除副本'),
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
    } else {
      db.organize(rows, hide: action == '移出书架');
    }
    selected.clear();
    group = '全部';
    refresh();
  }

  Future<void> detail(Book b) async {
    String name = b.title, author = b.author, desc = b.description;
    XFile? custom;
    final length = await db.file(b).length();
    if (!mounted) return;
    final save = await showModalBottomSheet<bool>(
      backgroundColor: Color.alphaBlend(
        ink(b).withAlpha(20),
        Theme.of(context).colorScheme.surface,
      ),
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, rebuild) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            0,
            24,
            24 + MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 132, child: Cover(b)),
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
              Text(
                '${b.format.name.toUpperCase()}  ·  ${displayPath(b.group)}  ·  ${status(b)}  ·  ${(length / 1048576).toStringAsFixed(2)} MB',
              ),
              TextFormField(
                initialValue: name,
                decoration: const InputDecoration(labelText: '书名'),
                onChanged: (v) => name = v.trim(),
              ),
              TextFormField(
                initialValue: author,
                decoration: const InputDecoration(labelText: '作者'),
                onChanged: (v) => author = v.trim(),
              ),
              TextFormField(
                initialValue: desc,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '简介'),
                onChanged: (v) => desc = v.trim(),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('打开阅读'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('保存修改'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (save == false) {
      await read(b);
      return;
    }
    if (save != true || name.isEmpty) return;
    if (custom != null) {
      final dest = File('${db.file(b).path}.cover');
      try {
        await custom!.saveTo(dest.path);
        await FileImage(dest).evict();
        await ResizeImage(FileImage(dest), width: 360).evict();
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
  late final folders = Folders(db);
  late bool byFolder = db.pref('view', '全部书籍') == '文件夹';
  late int tab = db.pref('start', '阅读') == '书架' ? 1 : 0;
  String root = '', filter = '全部';
  bool searching = false;
  Color get accent => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff96dbbc)
      : const Color(0xff13654f);
  @override
  void initState() {
    super.initState();
    if (db.pref('start', '阅读') == '上次阅读')
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final b = db.books.where((b) => !b.hidden && b.updated > 0).firstOrNull;
        if (mounted && b != null && db.file(b).existsSync()) read(b);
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
  }) => showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => ListView(
      shrinkWrap: true,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 20, 12),
          child: Text(title, style: heading),
        ),
        for (final v in opts)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 22),
            leading: path
                ? Icon(v.isEmpty ? f.FLucideIcons.house : f.FLucideIcons.folder)
                : null,
            title: Text(path ? displayPath(v) : v),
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
  Future<void> folderEditor([String? old]) async {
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
        context: context,
        builder: (ctx) => AlertDialog(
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
        folders.create(root, value);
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
                        onTap: () => setState(() => root = p),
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
        const SizedBox(height: 20),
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
              Icon(f.FLucideIcons.bookOpen, size: 56, color: accent),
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
      padding: const EdgeInsets.all(20),
      children: [
        if (b != null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: GestureDetector(onTap: () => read(b), child: Cover(b)),
                ),
                const SizedBox(width: 18),
                Expanded(
                  flex: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '正在读',
                        style: TextStyle(color: accent, fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        b.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 21,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        progress(b),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                      const SizedBox(height: 13),
                      LinearProgressIndicator(
                        value: b.progress.clamp(0, 100) / 100,
                        color: accent,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => read(b),
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Theme.of(context)
                              .colorScheme
                              .surface,
                          padding: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('继续阅读   →'),
                      ),
                    ],
                  ),
                ),
              ],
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

  Widget settings() {
    final prefs = Appearance(db);
    f.FTile item(IconData icon, String title, String value, VoidCallback fn) =>
        f.FTile(
          prefix: Icon(icon, size: 19, color: accent),
          title: Text(title),
          details: Text(value),
          suffix: const Icon(f.FLucideIcons.chevronRight, size: 16),
          onPress: fn,
        );
    Future<void> option(
      String key,
      String label,
      List<String> values,
      String current,
    ) async {
      final value = await choose(label, values, current: current);
      if (value == null) return;
      db.prefer(key, value);
      if (key == 'themeName') {
        themeMode.value = ThemeMode.values[values.indexOf(value)];
        db.prefer('theme', themeMode.value.name);
      }
      if (key == 'view') {
        byFolder = value == '文件夹';
        root = '';
        grid = value == '三列网格';
        db.prefer('layout', grid ? 'grid' : 'list');
      }
      refresh();
    }

    f.FTile opt(
      IconData ic,
      String label,
      String key,
      List<String> choices,
      String value,
    ) => item(ic, label, value, () => option(key, label, choices, value));
    return ListView(
      key: const PageStorageKey('settings'),
      padding: const EdgeInsets.all(18),
      children: [
        f.FTileGroup(
          label: const Text('外观与启动'),
          children: [
            opt(f.FLucideIcons.sunMoon, '应用外观', 'themeName', [
              '跟随系统',
              '浅色',
              '深色',
            ], db.pref('themeName', '跟随系统')),
            opt(f.FLucideIcons.house, '启动页面', 'start', [
              '阅读',
              '书架',
              '上次阅读',
            ], db.pref('start', '阅读')),
            opt(
              f.FLucideIcons.layoutGrid,
              '书架布局',
              'view',
              ['三列网格', '列表', '文件夹'],
              byFolder
                  ? '文件夹'
                  : grid
                  ? '三列网格'
                  : '列表',
            ),
          ],
        ),
        const SizedBox(height: 24),
        f.FTileGroup(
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
                await prefs.panel(context, e.$2, () {});
                prefs.release();
                refresh();
              }),
            opt(f.FLucideIcons.listTree, '文本与分章', 'chapters', [
              '自动识别',
              '保留独立卷页',
            ], db.pref('chapters', '自动识别')),
          ],
        ),
        const SizedBox(height: 24),
        f.FTileGroup(
          label: const Text('应用'),
          children: [
            item(
              f.FLucideIcons.download,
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
              '0.6.3',
              () => showAboutDialog(
                context: context,
                applicationName: '栖页',
                applicationVersion: '0.6.3',
                children: [const Text('本地阅读 · TXT、EPUB、PDF')],
              ),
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
      if (root.isNotEmpty) root = parentOf(root);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final editing = selected.isNotEmpty;
    final hidden = group == '已移除';
    final inFolder = byFolder && !hidden && !searching;
    final books = db.books.where((b) => !b.hidden).toList();
    final list = db.books
        .where(
          (b) =>
              b.hidden == hidden &&
              (!hidden || db.file(b).existsSync()) &&
              (!inFolder || b.group == root) &&
              (hidden ||
                  byFolder ||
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
      if (!grid || inFolder)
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
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Cover(b),
                  if (checked)
                    const ColoredBox(
                      color: Colors.black45,
                      child: Icon(Icons.check_circle, color: Colors.white),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            Text(
              b.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            SizedBox(
              height: 33,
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
      canPop: !inner,
      onPopInvokedWithResult: (ok, _) {
        if (!ok) back();
      },
      child: Scaffold(
        backgroundColor: tab == 2 ? colors.surfaceContainerLow : null,
        appBar: AppBar(
          backgroundColor: tab == 2 ? colors.surfaceContainerLow : null,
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
                  if (tab == 1 && !searching) ...[
                    IconButton(
                      tooltip: '搜索',
                      onPressed: () => setState(() => searching = true),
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
                      icon: const Icon(f.FLucideIcons.arrowDownWideNarrow),
                    ),
                  ],
                  if (tab != 2 && !searching && !hidden)
                    IconButton(
                      tooltip: '导入',
                      icon: const Icon(f.FLucideIcons.circlePlus),
                      onPressed: busy
                          ? null
                          : () async {
                              final v = await choose('添加书籍', ['导入书籍', '扫描文件夹']);
                              if (v != null && mounted) pick(v == '扫描文件夹');
                            },
                    ),
                ],
          bottom: busy
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(3),
                  child: LinearProgressIndicator(),
                )
              : null,
        ),
        bottomNavigationBar: editing
            ? SafeArea(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final action in [
                      if (hidden) '恢复' else ...['移动到', '移出书架'],
                      '删除副本',
                    ])
                      TextButton(
                        onPressed: () => manage(action),
                        child: Text(action),
                      ),
                  ],
                ),
              )
            : f.FBottomNavigationBar(
                index: tab,
                onChange: changeTab,
                children: [
                  for (final i in [0, 1, 2])
                    f.FBottomNavigationBarItem(
                      icon: AnimatedScale(
                        scale: tab == i ? 1.11 : 1,
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          [
                            f.FLucideIcons.bookOpen,
                            f.FLucideIcons.libraryBig,
                            f.FLucideIcons.settings2,
                          ][i],
                          color: i == tab ? accent : null,
                        ),
                      ),
                      label: Text(
                        ['阅读', '书架', '设置'][i],
                        style: TextStyle(color: i == tab ? accent : null),
                      ),
                    ),
                ],
              ),
        body: SafeArea(
          child: AnimatedSwitcher(
            duration: duration,
            reverseDuration: const Duration(milliseconds: 110),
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
                      key: PageStorageKey(
                        'shelf:$root:$byFolder:$hidden:$searching',
                      ),
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (!editing && !hidden && !searching) ...[
                                  if (root.isEmpty)
                                    Container(
                                      padding: const EdgeInsets.all(4),
                                      margin: const EdgeInsets.only(bottom: 16),
                                      decoration: BoxDecoration(
                                        color: colors.surfaceContainerLow,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Row(
                                        children: [
                                          for (final v in [false, true])
                                            Expanded(
                                              child: GestureDetector(
                                                onTap: () => setState(() {
                                                  byFolder = v;
                                                  db.prefer(
                                                    'view',
                                                    v ? '文件夹' : '全部书籍',
                                                  );
                                                }),
                                                child: AnimatedContainer(
                                                  duration: const Duration(
                                                    milliseconds: 160,
                                                  ),
                                                  alignment: Alignment.center,
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 10,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: byFolder == v
                                                        ? colors.surface
                                                        : Colors.transparent,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          11,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    v ? '文件夹' : '全部书籍',
                                                    style: TextStyle(
                                                      color: byFolder == v
                                                          ? accent
                                                          : colors
                                                                .onSurfaceVariant,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  if (inFolder) ...[
                                    folderGrid(books),
                                    Text(
                                      (root.isEmpty ? '未归类  ' : '本层书籍  ') +
                                          list.length.toString(),
                                      style: heading,
                                    ),
                                  ] else
                                    Row(
                                      children: [
                                        Expanded(
                                          child: SingleChildScrollView(
                                            scrollDirection: Axis.horizontal,
                                            child: Row(
                                              children: [
                                                for (final v in [
                                                  '全部',
                                                  '在读',
                                                  '未读',
                                                  '已读',
                                                ])
                                                  TextButton(
                                                    onPressed: () => setState(
                                                      () => filter = v,
                                                    ),
                                                    style: TextButton.styleFrom(
                                                      minimumSize: const Size(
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
                                                          : colors.onSurface,
                                                    ),
                                                    child: Text(
                                                      v == '全部'
                                                          ? '全部 ' +
                                                                books.length
                                                                    .toString()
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
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
                          sliver: grid && !inFolder
                              ? SliverGrid.builder(
                                  itemCount: list.length,
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount:
                                            MediaQuery.sizeOf(context).width <
                                                350
                                            ? 2
                                            : 3,
                                        crossAxisSpacing: 13,
                                        mainAxisSpacing: 16,
                                        mainAxisExtent:
                                            (MediaQuery.sizeOf(context).width -
                                                    66) /
                                                (MediaQuery.sizeOf(context)
                                                            .width <
                                                        350
                                                    ? 2
                                                    : 3) *
                                                1.42 +
                                            MediaQuery.textScalerOf(context)
                                                .scale(46) +
                                            40,
                                      ),
                                  itemBuilder: (_, i) => tile(list[i]),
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
    );
  }
}
