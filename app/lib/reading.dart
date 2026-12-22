import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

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
  double size = 19;
  bool controls = true, restoring = false;
  Timer? delay;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (format != BookFormat.pdf) load();
  }

  Future<void> load() async {
    try {
      final toc = await compute(
        format == BookFormat.txt ? indexText : indexEpub,
        path,
      );
      if (!mounted) return;
      sections = toc;
      final saved = widget.book.anchor.split('|');
      final i = sections.indexWhere((s) => keyOf(s) == saved.first);
      await showSection(
        i < 0 ? 0 : i,
        i < 0 ? 0 : double.tryParse(saved.last) ?? 0,
      );
    } catch (_) {
      if (mounted) setState(() => error = '打开失败，请检查文件是否完整。TXT 暂支持 UTF-8 编码。');
    }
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

  void restore(double ratio) {
    restoring = true;
    final id = revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || id != revision) return;
      if (scroll.hasClients)
        scroll.jumpTo(scroll.position.maxScrollExtent * ratio.clamp(0.0, 1.0));
      restoring = false;
      record();
    });
  }

  Future<void> showSection(int i, [double ratio = 0]) async {
    if (i < 0 || i >= sections.length) return;
    flush();
    final id = ++revision;
    setState(() {
      body = null;
      error = null;
      current = i;
    });
    try {
      final text = await (format == BookFormat.txt ? readText : readEpub)(
        path,
        sections[i],
      );
      if (!mounted || revision != id) return;
      setState(() => body = text);
      restore(ratio);
    } catch (_) {
      if (mounted && revision == id)
        setState(() => error = '本节无法读取，请切换章节或检查文件编码。');
    }
  }

  void record() {
    if (restoring || body == null) return;
    schedule('${keyOf(sections[current])}|${fraction.toStringAsFixed(7)}');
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
    scroll.dispose();
    super.dispose();
  }

  void resize(double by) {
    final ratio = fraction;
    setState(() => size = (size + by).clamp(14.0, 32.0).toDouble());
    restore(ratio);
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
    final pdf = format == BookFormat.pdf;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          controls ? widget.book.title : '',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          if (!pdf && sections.isNotEmpty)
            IconButton(
              onPressed: contents,
              tooltip: '目录',
              icon: const Icon(Icons.toc_rounded),
            ),
        ],
      ),
      body: SafeArea(
        child: pdf
            ? PdfViewer.file(
                path,
                initialPageNumber: int.tryParse(widget.book.anchor) ?? 1,
                params: PdfViewerParams(
                  onPageChanged: (page) {
                    if (page != null && mounted) schedule(page.toString());
                  },
                ),
              )
            : error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(error!),
                ),
              )
            : body == null
            ? const Center(child: CircularProgressIndicator())
            : NotificationListener<ScrollUpdateNotification>(
                onNotification: (event) {
                  record();
                  return false;
                },
                child: GestureDetector(
                  onTap: () => setState(() => controls = !controls),
                  child: SingleChildScrollView(
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(22, 10, 22, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          body!,
                          style: TextStyle(
                            fontSize: size,
                            height: 1.85,
                            letterSpacing: 0.5,
                          ),
                        ),
                        if (current + 1 < sections.length)
                          TextButton(
                            onPressed: () => showSection(current + 1),
                            child: const Text('下一节'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
      bottomNavigationBar: pdf || !controls || sections.isEmpty
          ? null
          : SafeArea(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: '上一节',
                    onPressed: current > 0
                        ? () => showSection(current - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  IconButton(
                    tooltip: '缩小',
                    onPressed: () => resize(-1),
                    icon: const Icon(Icons.text_decrease_rounded),
                  ),
                  Text('${current + 1} / ${sections.length}'),
                  IconButton(
                    tooltip: '放大',
                    onPressed: () => resize(1),
                    icon: const Icon(Icons.text_increase_rounded),
                  ),
                  IconButton(
                    tooltip: '下一节',
                    onPressed: current + 1 < sections.length
                        ? () => showSection(current + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
            ),
    );
  }
}
