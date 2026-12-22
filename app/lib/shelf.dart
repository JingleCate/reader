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
          Positioned(
            right: -15,
            bottom: -22,
            child: Icon(
              Icons.spa_outlined,
              size: 82,
              color: Colors.white.withAlpha(35),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(9),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 90,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 18,
                      child: Divider(color: Color(0xffe7c991), thickness: 2),
                    ),
                    Text(
                      b.title,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                        height: 1.45,
                      ),
                    ),
                    if (b.author.isNotEmpty)
                      Text(
                        b.author,
                        maxLines: 1,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                  ],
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
          .showSnackBar(SnackBar(content: Text(message)));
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
        final match = RegExp(r'^《([^》]+)》\s*(?:作者[：:]?)?\s*(.*)$')
            .firstMatch(b.title);
        if (match != null) {
          b.title = match.group(1)!;
          b.author = match.group(2)!;
        }
      }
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
      toast(ok + errors == 0 ? '没有找到支持的书籍' : '已处理 $ok 本，失败 $errors 本，重复文件已合并');
    } catch (_) {
      toast('无法读取所选位置');
    } finally {
      busy = false;
      refresh();
    }
  }

  Future<void> read(Book b) async {
    if (busy) return;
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
    if (action == '分组') {
      String name = rows.first.group;
      final result = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('移至分组'),
          content: TextFormField(
            initialValue: name,
            autofocus: true,
            maxLength: 24,
            decoration: const InputDecoration(hintText: '输入组名，留空取消分组'),
            onChanged: (v) => name = v.trim(),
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
      if (result == null) return;
      if (['全部', '已移除'].contains(result)) {
        toast('请换一个组名');
        return;
      }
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
                '${b.format.name.toUpperCase()}  ·  ${b.group.isEmpty ? '未分组' : b.group}  ·  ${status(b)}  ·  ${(length / 1048576).toStringAsFixed(2)} MB',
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
      ? '阅读中'
      : '${b.progress}%';
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hidden = group == '已移除';
    final groups = {
      '全部',
      ...db.books
          .where((b) => !b.hidden && b.group.isNotEmpty)
          .map((b) => b.group),
      if (db.books.any((b) => b.hidden && db.file(b).existsSync())) '已移除',
    };
    final list = db.books
        .where(
          (b) =>
              b.hidden == hidden &&
              (!hidden || db.file(b).existsSync()) &&
              (hidden || group == '全部' || b.group == group) &&
              '${b.title} ${b.author}'.toLowerCase().contains(query),
        )
        .toList();
    if (sort == '书名') list.sort((a, b) => a.title.compareTo(b.title));
    if (sort == '格式')
      list.sort((a, b) => a.format.index.compareTo(b.format.index));
    if (sort == '最近阅读') list.sort((a, b) => b.updated.compareTo(a.updated));
    final recent = db.books
        .where((b) => !b.hidden && b.updated > 0)
        .firstOrNull;
    final editing = selected.isNotEmpty;
    Widget tile(Book b) {
      final checked = selected.contains(b);
      final cover = Stack(
        fit: StackFit.expand,
        children: [
          Cover(b),
          if (checked)
            const ColoredBox(
              color: Colors.black38,
              child: Center(
                child: Icon(Icons.check_circle_rounded, color: Colors.white),
              ),
            ),
        ],
      );
      void open() {
        if (hidden || editing) {
          toggle(b);
        } else {
          read(b);
        }
      }

      final more = IconButton(
        tooltip: '书籍详情',
        iconSize: 20,
        visualDensity: VisualDensity.compact,
        onPressed: () => detail(b),
        icon: const Icon(Icons.more_horiz_rounded),
      );
      if (!grid)
        return ListTile(
          contentPadding: EdgeInsets.zero,
          onTap: open,
          onLongPress: () => toggle(b),
          leading: SizedBox(width: 40, height: 56, child: cover),
          title: Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            '${b.author}  ${b.format.name.toUpperCase()} · ${status(b)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: editing || hidden ? null : more,
        );
      return GestureDetector(
        onTap: open,
        onLongPress: () => toggle(b),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: cover),
            const SizedBox(height: 7),
            Text(
              b.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            SizedBox(
              height: 32,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      status(b),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (!editing && !hidden) more,
                ],
              ),
            ),
          ],
        ),
      );
    }

    return PopScope(
      canPop: !editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(selected.clear);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            editing ? '已选 ${selected.length} 本' : '栖页',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 26),
          ),
          leading: editing
              ? IconButton(
                  onPressed: () => setState(selected.clear),
                  icon: const Icon(Icons.close_rounded),
                )
              : null,
          actions: editing
              ? [
                  TextButton(
                    onPressed: () => setState(() => selected.addAll(list)),
                    child: const Text('全选'),
                  ),
                ]
              : [
                  PopupMenuButton<String>(
                    enabled: !busy,
                    tooltip: '导入',
                    icon: const Icon(Icons.add_circle_outline_rounded),
                    onSelected: (s) => pick(s == '扫描文件夹'),
                    itemBuilder: (_) => [
                      for (final s in ['导入书籍', '扫描文件夹'])
                        PopupMenuItem(value: s, child: Text(s)),
                    ],
                  ),
                ],
        ),
        bottomNavigationBar: !editing
            ? null
            : SafeArea(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final action in [
                      if (hidden) '恢复' else ...['分组', '移出书架'],
                      '删除副本',
                    ])
                      TextButton(
                        onPressed: () => manage(action),
                        child: Text(action),
                      ),
                  ],
                ),
              ),
        body: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    children: [
                      if (busy) const LinearProgressIndicator(),
                      if (!editing && db.books.isNotEmpty)
                        TextField(
                          controller: search,
                          onChanged: (v) =>
                              setState(() => query = v.trim().toLowerCase()),
                          decoration: InputDecoration(
                            hintText: '搜索书名或作者',
                            prefixIcon: const Icon(Icons.search_rounded),
                            filled: true,
                            fillColor: colors.surfaceContainer,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      if (recent != null &&
                          query.isEmpty &&
                          group == '全部' &&
                          !editing)
                        GestureDetector(
                          onTap: () => read(recent),
                          child: Container(
                            margin: const EdgeInsets.only(top: 20),
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(22),
                              gradient: LinearGradient(
                                colors: [
                                  ink(recent),
                                  Color.lerp(ink(recent), Colors.black, .36)!,
                                ],
                              ),
                            ),
                            child: Row(
                              children: [
                                SizedBox(height: 108, child: Cover(recent)),
                                const SizedBox(width: 18),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        '继续阅读',
                                        style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                          letterSpacing: 2,
                                        ),
                                      ),
                                      const SizedBox(height: 7),
                                      Text(
                                        recent.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 19,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        status(recent),
                                        style: const TextStyle(
                                          color: Colors.white70,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.arrow_forward_rounded,
                                  color: Colors.white,
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (groups.length > 1 && !editing)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final g in groups)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    right: 8,
                                    top: 12,
                                  ),
                                  child: ChoiceChip(
                                    showCheckmark: false,
                                    label: Text(g),
                                    selected: g == group,
                                    onSelected: (_) =>
                                        setState(() => group = g),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (db.books.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '书架 · ${list.length}',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              PopupMenuButton<String>(
                                onSelected: (v) {
                                  db.prefer('sort', v);
                                  setState(() => sort = v);
                                },
                                itemBuilder: (_) => [
                                  for (final v in ['最近阅读', '书名', '格式'])
                                    PopupMenuItem(value: v, child: Text(v)),
                                ],
                                child: Row(
                                  children: [
                                    Text(sort),
                                    const Icon(Icons.expand_more_rounded),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () {
                                  setState(() => grid = !grid);
                                  db.prefer('layout', grid ? 'grid' : 'list');
                                },
                                tooltip: '切换布局',
                                icon: Icon(
                                  grid
                                      ? Icons.view_list_rounded
                                      : Icons.grid_view_rounded,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (list.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_stories_outlined,
                          size: 58,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          query.isEmpty ? '从一本书开始' : '没有找到相关书籍',
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 10),
                        const Text('TXT  ·  EPUB  ·  PDF'),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: busy ? null : () => pick(false),
                          child: const Text('导入书籍'),
                        ),
                        TextButton(
                          onPressed: busy ? null : () => pick(true),
                          child: const Text('扫描文件夹'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
                  sliver: grid
                      ? SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount:
                                    (MediaQuery.sizeOf(context).width / 115)
                                        .floor()
                                        .clamp(2, 6)
                                        .toInt(),
                                mainAxisExtent: 225,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 16,
                              ),
                          itemCount: list.length,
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
    );
  }
}
