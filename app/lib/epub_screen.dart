import 'chapter_drawer.dart';
import 'glass.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'appearance.dart';
import 'epub_doc.dart';
import 'library.dart';

class EpubScreen extends StatefulWidget {
  final Library db;
  final Book book;
  final String initial;
  const EpubScreen(this.db, this.book, this.initial, {super.key});
  @override
  State<EpubScreen> createState() => _EpubState();
}

class _EpubState extends State<EpubScreen> {
  late final prefs = Appearance(widget.db);
  late final path = widget.db.file(widget.book).path;
  final original = true;
  int percent = 0;
  final web = WebViewController();
  final history = <String>[];
  EpubIndex? index;
  String resource = '', position = '', url = '', fragment = '';
  List<num> point = [-1, 0, 0];
  File? temp;
  bool loading = true, failed = false, bars = false;
  int epoch = 0;
  String chapterName = '';
  int page = 1, total = 1;
  int get current => index!.spine.indexOf(resource);
  @override
  void initState() {
    super.initState();
    prefs.bind(turn);
    start();
  }

  Future<void> start() async {
    try {
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.addJavaScriptChannel(
        'Qiye',
        onMessageReceived: (m) => receive(m.message),
      );
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (r) =>
              r.url.startsWith('file:') &&
                  Uri.parse(r.url).path == Uri.parse(url).path
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageFinished: (u) async {
            if (!mounted || Uri.parse(u).path != Uri.parse(url).path) return;
            try {
              await web.runJavaScript(script);
              if (mounted && Uri.parse(u).path == Uri.parse(url).path)
                setState(() => loading = false);
            } catch (_) {
              if (mounted) setState(() => failed = true);
            }
          },
        ),
      );
      index = await publication(path);
      if (mounted) await resume(widget.initial);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> resume(String saved) {
    final parts = saved.split('|');
    final key = Uri.decodeComponent(parts.first);
    return open(
      key.isEmpty ? index!.spine.first : key,
      at: parts.length == 4
          ? parts.skip(1).map(num.parse).toList()
          : [-1, 0, double.tryParse(parts.last) ?? 0],
    );
  }

  Future<void> open(String href, {List<num> at = const [-1, 0, 0]}) async {
    final token = ++epoch;
    url = '';
    setState(() {
      loading = true;
      failed = false;
    });
    final parts = href.split('#');
    resource = parts.first;
    chapterName =
        index!.toc
            .where((e) => e.href.split('#').first == resource)
            .firstOrNull
            ?.label ??
        '';
    page = total = 1;
    fragment = parts.length > 1 ? parts.last : '';
    point = at;
    try {
      const css =
          'img,svg{max-width:100%;height:auto}body{overflow-wrap:anywhere;}';
      final content = await chapterHtml(path, resource, original, css);
      if (!mounted || epoch != token) return;
      final f = await File(
        '${Directory.systemTemp.path}/qiye-${DateTime.now().microsecondsSinceEpoch}.html',
      ).writeAsString(content);
      if (!mounted || epoch != token) {
        await f.delete();
        return;
      }
      cleanup();
      temp = f;
      url = f.uri.toString();
      await web.loadFile(f.path);
    } catch (_) {
      if (mounted && token == epoch) setState(() => failed = true);
    }
  }

  void cleanup() {
    final f = temp;
    if (f != null && f.existsSync()) f.deleteSync();
  }

  String get script =>
      '''
 (function(){
 const blocks=Array.from(document.querySelectorAll('h1,h2,h3,h4,p,li,pre,blockquote,figure,img'));
 const send=(...args)=>Qiye.postMessage(JSON.stringify([$epoch,...args]));
 const max=()=>Math.max(0,document.documentElement.scrollHeight-innerHeight);
 const pos=()=>{
 let i=blocks.findIndex(b=>b.getBoundingClientRect().bottom>0);
 const r=blocks[i]?.getBoundingClientRect();
 return [i,r?-r.top/Math.max(1,r.height):0,scrollY/Math.max(1,max())];
 };
 function restore([i,f,y]){
 const r=blocks[i]?.getBoundingClientRect();
 scrollTo(0,r?scrollY+r.top+f*r.height:y*max());
 }
 let id=${jsonEncode(fragment)};
 const el=document.getElementById(id)||document.getElementsByName(id)[0];
 if(id&&el)el.scrollIntoView();else restore(${jsonEncode(point)});
 let last=pos(),timer;
 const save=()=>{last=pos();const n=Math.max(1,Math.ceil(max()/(innerHeight*.9))+1);
 send('pos',last,scrollY>=max()-1?n:1+Math.floor((scrollY+.5)/(innerHeight*.9)),n,document.querySelector('h1,h2,h3')?.textContent?.trim().slice(0,100)||'')};
 save();
 addEventListener('scroll',()=>{clearTimeout(timer);timer=setTimeout(save,100)},{passive:true});
 addEventListener('resize',()=>{restore(last);save()});
 addEventListener('click',e=>{
 e.preventDefault();const a=e.target.closest('a');
 save();if(a)send('link',a.getAttribute('href')||'');else send('tap',e.clientX/innerWidth);
 },true);
 window.nextPage=d=>{if(d>0?scrollY>=max()-1:scrollY<=1)send('edge',d);else scrollBy(0,d*innerHeight*.9)};
 })()
 ''';
  void receive(String message) {
    if (!mounted) return;
    final m = jsonDecode(message) as List;
    if (m.first != epoch) return;
    switch (m[1]) {
      case 'pos':
        point = List<num>.from(m[2]);
        position = [Uri.encodeComponent(resource), ...point].join('|');
        if (current >= 0)
          percent =
              ((current + point.last.clamp(0, 1)) * 100 / index!.spine.length)
                  .floor();
        setState(() {
          page = m[3];
          total = m[4];
          if (chapterName.isEmpty) chapterName = m[5];
        });

        break;
      case 'link':
        final href = target(resource, m[2]);
        if (href.isNotEmpty) {
          history.add(position);
          open(href);
        }
        break;
      case 'tap':
        final d = prefs.tap((m[2] as num).toDouble());
        if (d == 2) return;
        if (d == 0) {
          setState(() => bars = !bars);
        } else {
          turn(d);
        }
        break;
      case 'edge':
        step(m[2]);
        break;
    }
  }

  Future<void> turn(int d) async {
    if (!loading && !failed) await web.runJavaScript('window.nextPage($d)');
  }

  void step(int d) {
    final i = current + d;
    if (!loading && current >= 0 && i >= 0 && i < index!.spine.length)
      open(index!.spine[i], at: [-1, 0, d < 0 ? 1 : 0]);
  }

  Future<void> toc() async {
    final list = index!.toc;
    if (list.isEmpty) return;
    final current = list.lastIndexWhere(
      (e) => e.href.split('#').first == resource,
    );
    final item = await showGeneralDialog<int>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭目录',
      barrierColor: qiyeBarrier,
      pageBuilder: (_, _, _) => Theme(
        data: paperTheme(prefs.theme >= 3),
        child: ChapterDrawer(widget.book.title, [
          for (final (i, e) in list.indexed)
            (title: e.label, resource: e.group, start: i, end: i + 1),
        ], current < 0 ? 0 : current),
      ),
    );
    if (mounted && item != null) {
      history.clear();
      open(list[item].href);
    }
  }

  @override
  void dispose() {
    prefs.release();
    cleanup();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => prefs.systemBars(
    PopScope(
      canPop: history.isEmpty && !bars,
      onPopInvokedWithResult: (ok, _) {
        if (!ok) {
          if (history.isNotEmpty) {
            resume(history.removeLast());
          } else {
            setState(() => bars = false);
          }
        }
      },
      child: Scaffold(
        backgroundColor: prefs.paper,
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Column(
                children: [
                  if (prefs.header)
                    readerLine(
                      widget.book.title,
                      '${percent}%',
                      prefs,
                      true,
                      bars,
                    ),
                  Expanded(child: WebViewWidget(controller: web)),
                  if (prefs.footer)
                    readerLine(chapterName, '$page/$total', prefs, false, bars),
                ],
              ),
              if (loading || failed)
                ColoredBox(
                  color: prefs.paper,
                  child: Center(
                    child: failed
                        ? TextButton(
                            onPressed: () => index == null
                                ? Navigator.maybePop(context)
                                : open(index!.spine.first),
                            child: Text(
                              index == null ? '无法打开 EPUB，返回书架' : '章节无法显示，回到开头',
                            ),
                          )
                        : const CircularProgressIndicator(),
                  ),
                ),

              if (bars || failed || history.isNotEmpty)
                Align(
                  alignment: Alignment.topCenter,
                  child: Theme(
                    data: paperTheme(prefs.theme >= 3),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            prefs.paper,
                            prefs.paper,
                            prefs.paper.withValues(alpha: 0),
                          ],
                          stops: const [0, .8, 1],
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
                        child: ReaderBar(
                          platformView: true,
                          title: history.isEmpty ? widget.book.title : '返回原文',
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('返回阅读'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (index != null && bars)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Theme(
                      data: paperTheme(prefs.theme >= 3),
                      child: Frost(
                        platformView: true,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            IconButton(
                              onPressed: current > 0 ? () => step(-1) : null,
                              icon: const Icon(Icons.chevron_left),
                            ),
                            Expanded(
                              child: TextButton(
                                onPressed: toc,
                                child: const Text('目录'),
                              ),
                            ),
                            IconButton(
                              onPressed:
                                  current >= 0 &&
                                      current + 1 < index!.spine.length
                                  ? () => step(1)
                                  : null,
                              icon: const Icon(Icons.chevron_right),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
