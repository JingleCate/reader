import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

import 'library.dart';
import 'reading.dart';

void main() => runApp(const ReaderApp());

class ReaderApp extends StatelessWidget {
  const ReaderApp({super.key});
  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness mode) {
      final dark = mode == Brightness.dark;
      final paper = dark ? const Color(0xff191e1d) : const Color(0xfffaf9f5);
      return ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff22685a),
          brightness: mode,
        ).copyWith(surface: paper),
        scaffoldBackgroundColor: paper,
        appBarTheme: AppBarTheme(
          backgroundColor: paper,
          surfaceTintColor: Colors.transparent,
        ),
      );
    }

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '栖页',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: const Shelf(),
    );
  }
}

class Shelf extends StatefulWidget {
  const Shelf({super.key});
  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  Library? library;
  bool busy = false, failed = false;
  String query = '';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final root = await getApplicationSupportDirectory();
      final db = Library(Directory('${root.path}/library'));
      await db.load();
      if (mounted) {
        setState(() => library = db);
      } else {
        db.close();
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    library?.close();
    super.dispose();
  }

  Future<void> pick() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final files = await openFiles(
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
      int errors = 0;
      for (final f in files) {
        try {
          await library!.add(f);
        } catch (_) {
          errors++;
        }
      }
      if (mounted && files.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              errors == 0
                  ? '已处理 ${files.length} 本书，重复文件自动合并'
                  : '有 $errors 个文件无法导入，请检查格式和空间',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法访问所选文件')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> read(Book b) async {
    if (busy) return;
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => Reading(library!, b)));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final db = library;
    if (db == null)
      return Scaffold(
        body: Center(
          child: failed
              ? TextButton(
                  onPressed: () {
                    setState(() => failed = false);
                    load();
                  },
                  child: const Text('书架加载失败，点击重试'),
                )
              : const CircularProgressIndicator(),
        ),
      );
    final all = db.books
        .where((b) => b.title.toLowerCase().contains(query.toLowerCase()))
        .toList();
    final recent = db.books.where((b) => b.updated > 0).firstOrNull;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '栖页',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: '导入书籍',
            onPressed: busy ? null : pick,
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (busy) const LinearProgressIndicator(),
            if (db.books.isEmpty)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_stories_outlined,
                        size: 64,
                        color: colors.primary,
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        '从一本书开始',
                        style: TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text('支持 TXT、EPUB 和 PDF'),
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: busy ? null : pick,
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('导入书籍'),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: TextField(
                  onChanged: (s) => setState(() => query = s.trim()),
                  decoration: InputDecoration(
                    hintText: '搜索书名',
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: colors.surfaceContainer,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  children: [
                    if (recent != null && query.isEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 18),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.all(16),
                          onTap: () => read(recent),
                          leading: const Icon(Icons.bookmark_rounded),
                          title: const Text(
                            '继续阅读',
                            style: TextStyle(fontSize: 13),
                          ),
                          subtitle: Text(
                            recent.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.onPrimaryContainer,
                              fontSize: 19,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          trailing: const Icon(Icons.arrow_forward_rounded),
                        ),
                      ),
                    Text(
                      query.isEmpty
                          ? '全部书籍  ·  ${all.length}'
                          : '找到 ${all.length} 本',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 14),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 150,
                            mainAxisSpacing: 18,
                            crossAxisSpacing: 14,
                            childAspectRatio: 0.68,
                          ),
                      itemCount: all.length,
                      itemBuilder: (_, i) {
                        final b = all[i];
                        const palette = [
                          Color(0xff224e46),
                          Color(0xff734f42),
                          Color(0xff465572),
                          Color(0xff695766),
                          Color(0xff536044),
                        ];
                        return GestureDetector(
                          onTap: () => read(b),
                          child: Container(
                            decoration: BoxDecoration(
                              color:
                                  palette[int.parse(
                                        b.id.substring(0, 2),
                                        radix: 16,
                                      ) %
                                      palette.length],
                              borderRadius: BorderRadius.circular(8),
                              border: const Border(
                                left: BorderSide(
                                  color: Colors.black12,
                                  width: 5,
                                ),
                              ),
                            ),
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  b.format.name.toUpperCase(),
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                    letterSpacing: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Expanded(
                                  child: Text(
                                    b.title,
                                    maxLines: 4,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (b.updated > 0)
                                  const Icon(
                                    Icons.bookmark_rounded,
                                    color: Colors.white70,
                                    size: 15,
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
