import 'package:forui/forui.dart' as f;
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
  final labels = <String>[];
  final groups = <int>[];
  bool reverse = false;
  int target = 0;
  @override
  void initState() {
    super.initState();
    for (int i = 0; i < widget.sections.length; i++) {
      final s = widget.sections[i];
      final label = s.resource.isNotEmpty
          ? s.resource
          : volumeHeading.hasMatch(s.title)
          ? s.title
          : i > 0 && widget.sections[i - 1].resource.isEmpty
          ? labels.last
          : '';
      labels.add(label);
      if (label.isNotEmpty &&
          s.resource.isEmpty &&
          (i == 0 || label != labels[i - 1]))
        expanded.add(i);
      if (i == 0 || label != labels[i - 1]) groups.add(i);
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
    final currentGroup = groups.lastWhere((v) => v <= widget.current);
    final rows = <(int, bool)>[];
    final sections = widget.sections;
    for (int n = 0; n < groups.length - 1; n++) {
      final g = reverse ? groups.length - 2 - n : n;
      final start = groups[g], name = labels[start];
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
    if (target < 0) target = rows.indexOf((currentGroup, true));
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
                      icon: const Icon(f.FLucideIcons.x),
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        rows.isEmpty
                            ? const Center(child: Text('没有匹配章节'))
                            : ListView.builder(
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                controller: scroll,
                                padding: const EdgeInsets.only(
                                  top: 64,
                                  bottom: 80,
                                ),
                                itemExtent: 48,
                                itemCount: rows.length,
                                itemBuilder: (ctx, k) {
                                  final (i, header) = rows[k];
                                  final selected =
                                      !header && i == widget.current;
                                  final open =
                                      query.isNotEmpty || expanded.contains(i);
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
                                                    ? labels[i]
                                                    : sections[i].title ==
                                                          labels[i]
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
                                                f.FLucideIcons.bookOpen,
                                                size: 17,
                                                color: colors.primary,
                                              ),
                                            if (header && query.isEmpty)
                                              Icon(
                                                open
                                                    ? f.FLucideIcons.chevronDown
                                                    : f
                                                          .FLucideIcons
                                                          .chevronRight,
                                                size: 18,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: Frost(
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
                                prefixIcon: Icon(
                                  f.FLucideIcons.search,
                                  size: 22,
                                ),
                                border: InputBorder.none,
                              ),
                              onChanged: (_) {
                                if (scroll.hasClients) scroll.jumpTo(0);
                                setState(() {});
                              },
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: 0,
                          left: 0,
                          right: 0,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Frost(
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  TextButton(
                                    onPressed: () {
                                      FocusScope.of(context).unfocus();
                                      setState(locate);
                                    },
                                    child: const Text('当前章节'),
                                  ),
                                  if (query.isEmpty &&
                                      labels[currentGroup].isNotEmpty)
                                    TextButton(
                                      onPressed: () {
                                        if (!expanded.contains(currentGroup)) {
                                          setState(locate);
                                          return;
                                        }
                                        setState(
                                          () => expanded.remove(currentGroup),
                                        );
                                        WidgetsBinding.instance
                                            .addPostFrameCallback((_) {
                                              if (scroll.hasClients)
                                                scroll.jumpTo(
                                                  (target * 48.0).clamp(
                                                    0.0,
                                                    scroll
                                                        .position
                                                        .maxScrollExtent,
                                                  ),
                                                );
                                            });
                                      },
                                      child: Text(
                                        expanded.contains(currentGroup)
                                            ? '收起本卷'
                                            : '展开本卷',
                                      ),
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
    );
  }
}
