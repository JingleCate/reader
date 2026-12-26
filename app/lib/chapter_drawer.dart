import 'package:flutter/material.dart';

import 'glass.dart';
import 'novel.dart';

class ChapterDrawer extends StatefulWidget {
  const ChapterDrawer(this.title, this.sections, this.current, {super.key});
  final String title;
  final List<Section> sections;
  final int current;
  @override
  State<ChapterDrawer> createState() => _ChapterDrawerState();
}

class _ChapterDrawerState extends State<ChapterDrawer> {
  final search = TextEditingController();
  final scroll = ScrollController();
  final expanded = <int>{};
  final groups = <int>[];
  bool reverse = false;
  int target = 0;
  @override
  void initState() {
    super.initState();
    for (int i = 0; i < widget.sections.length; i++) {
      if (i == 0 ||
          widget.sections[i].resource != widget.sections[i - 1].resource)
        groups.add(i);
    }
    groups.add(widget.sections.length);
    locate();
  }

  void locate() {
    search.clear();
    expanded.add(groups.lastWhere((v) => v <= widget.current));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients)
        scroll.jumpTo(
          ((target - 2) * 48.0)
              .clamp(0.0, scroll.position.maxScrollExtent)
              .toDouble(),
        );
    });
  }

  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = search.text.trim().toLowerCase();
    final rows = <(int, bool)>[];
    final sections = widget.sections;
    for (int n = 0; n < groups.length - 1; n++) {
      final g = reverse ? groups.length - 2 - n : n;
      final start = groups[g], name = sections[start].resource;
      final matches = [
        for (int i = start; i < groups[g + 1]; i++)
          if (query.isEmpty ||
              (name + sections[i].title).toLowerCase().contains(query))
            i,
      ];
      if (matches.isEmpty) continue;
      if (name.isNotEmpty) rows.add((start, true));
      if (name.isEmpty || expanded.contains(start) || query.isNotEmpty) {
        for (final i in reverse ? matches.reversed : matches)
          rows.add((i, false));
      }
    }
    target = rows.indexOf((widget.current, false));
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: .85,
        child: Scaffold(
          backgroundColor: colors.surface,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      '目录',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 22,
                      ),
                    ),
                    subtitle: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                  Frost(
                    child: TextField(
                      controller: search,
                      textAlignVertical: TextAlignVertical.center,
                      maxLines: 1,
                      decoration: const InputDecoration(
                        hintText: '搜索章节',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          vertical: 14,
                          horizontal: 14,
                        ),
                        prefixIconConstraints: BoxConstraints.tightFor(
                          width: 48,
                          height: 48,
                        ),
                        prefixIcon: Icon(Icons.search, size: 22),
                        border: InputBorder.none,
                      ),
                      onChanged: (_) {
                        if (scroll.hasClients) scroll.jumpTo(0);
                        setState(() {});
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: rows.isEmpty
                        ? const Center(child: Text('没有匹配章节'))
                        : ListView.builder(
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            controller: scroll,
                            itemExtent: 48,
                            itemCount: rows.length,
                            itemBuilder: (ctx, k) {
                              final (i, header) = rows[k];
                              final selected = !header && i == widget.current;
                              final open = expanded.contains(i);
                              return Material(
                                color: selected
                                    ? colors.primary.withValues(alpha: .12)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(15),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: header
                                      ? (query.isNotEmpty
                                            ? null
                                            : () => setState(() {
                                                if (!expanded.remove(i))
                                                  expanded.add(i);
                                              }))
                                      : () => Navigator.pop(context, i),
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: header ? 6 : 14,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            header
                                                ? sections[i].resource
                                                : sections[i].title ==
                                                      sections[i].resource
                                                ? '卷扉页'
                                                : sections[i].title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontWeight: header || selected
                                                  ? FontWeight.bold
                                                  : FontWeight.normal,
                                              color: selected
                                                  ? colors.primary
                                                  : colors.onSurface,
                                            ),
                                          ),
                                        ),
                                        if (selected)
                                          Icon(
                                            Icons.menu_book_outlined,
                                            size: 17,
                                            color: colors.primary,
                                          ),
                                        if (header && query.isEmpty)
                                          Icon(
                                            open
                                                ? Icons.expand_more
                                                : Icons.chevron_right,
                                            size: 18,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Frost(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          TextButton(
                            onPressed: () {
                              FocusScope.of(context).unfocus();
                              setState(locate);
                            },
                            child: const Text('当前章节'),
                          ),
                          TextButton(
                            onPressed: () {
                              if (scroll.hasClients) scroll.jumpTo(0);
                              setState(() => reverse = !reverse);
                            },
                            child: Text(reverse ? '正序' : '倒序'),
                          ),
                        ],
                      ),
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
