import 'journal.dart';
import 'package:html/parser.dart' as html;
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
  const EpubScreen(this.db, this.book, {super.key});
  @override
  State<EpubScreen> createState() => _EpubState();
}

class _EpubState extends State<EpubScreen> {
  late final prefs = Appearance(widget.db);
  late final path = widget.db.file(widget.book).path;
  late bool original = widget.db.pref('epubStyle', '0') == '1';
  final web = WebViewController();
  final history = <String>[];
  EpubIndex? index;
  String resource = '', position = '', url = '', fragment = '';
  List<num> point = [-1, 0, 0];
  File? temp;
  bool loading = true, failed = false, bars = false;
  int epoch = 0;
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
      if (mounted) await resume(widget.book.anchor);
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
    fragment = parts.length > 1 ? parts.last : '';
    point = at;
    try {
      String rgb(Color c) => '#' + c.toARGB32().toRadixString(16).substring(2);
      final css =
          '''
 img,svg{max-width:100%;height:auto}body{overflow-wrap:anywhere;}
 ${original ? '' : """body{margin:${prefs.vertical}px ${prefs.margin}px;font:${prefs.size}px/${prefs.line} ${prefs.font.startsWith('本地') ? 'sans-serif' : prefs.family ?? 'sans-serif'};font-weight:${prefs.bold ? 600 : 400};text-align:${prefs.justify ? 'justify' : 'start'};letter-spacing:${prefs.spacing}px;color:${rgb(prefs.ink)};background:${rgb(prefs.paper)}} p{text-indent:${prefs.indent ? 2 : 0}em;margin-block:${prefs.gap ? prefs.line : 0}em} a{color:${prefs.theme >= 3 ? '#9bcdbd' : '#246858'}}"""}
 ''';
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
 const save=()=>{last=pos();send('pos',last)};
 save();
 addEventListener('scroll',()=>{clearTimeout(timer);timer=setTimeout(save,100)},{passive:true});
 addEventListener('resize',()=>restore(last));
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
          widget.book.progress =
              ((current + point.last.clamp(0, 1)) * 100 / index!.spine.length)
                  .floor();
        if (history.isEmpty) widget.db.mark(widget.book, position);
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
    final item = await qiyeSheet<Entry>(
      context: context,
      platformView: true,
      title: '目录',
      builder: (ctx) => ListView.builder(
        itemCount: list.length,
        itemBuilder: (_, i) {
          final e = list[i];
          return ListTile(
            contentPadding: EdgeInsets.only(
              left: 20 + 16.0 * e.depth.clamp(0, 6),
            ),
            selected: e.href.split('#').first == resource,
            title: Text(e.label),
            onTap: () => Navigator.pop(ctx, e),
          );
        },
      ),
    );
    if (mounted && item != null) {
      history.clear();
      open(item.href);
    }
  }

  @override
  void dispose() {
    prefs.release();
    cleanup();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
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
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            WebViewWidget(controller: web),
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
                          if (!loading && !failed)
                            IconButton(
                              tooltip: '书签与朗读',
                              icon: const Icon(Icons.bookmarks_outlined),
                              onPressed: () async {
                                final first = current, book = index!;
                                final here = [
                                  Uri.encodeComponent(resource),
                                  ...point,
                                ].join('|');
                                final title =
                                    book.toc
                                        .where(
                                          (e) =>
                                              e.href.split('#').first ==
                                              resource,
                                        )
                                        .firstOrNull
                                        ?.label ??
                                    '第 ${first + 1} 节';
                                await bookTools(
                                  context,
                                  widget.db,
                                  widget.book,
                                  here,
                                  '$title · ${widget.book.progress}%',
                                  (v) async {
                                    history.clear();
                                    await resume(v);
                                  },
                                  (part) async {
                                    if (part == 0) {
                                      final result = await web
                                          .runJavaScriptReturningResult(
                                            'JSON.stringify(Array.from(document.querySelectorAll("h1,h2,h3,h4,p,li,pre,blockquote")).filter(e=>e.getBoundingClientRect().bottom>0).map(e=>e.innerText).join(String.fromCharCode(10)))',
                                          );
                                      dynamic content = result;
                                      for (
                                        int n = 0;
                                        n < 2 &&
                                            content is String &&
                                            content.startsWith('"');
                                        n++
                                      ) {
                                        try {
                                          content = jsonDecode(content);
                                        } catch (_) {
                                          break;
                                        }
                                      }
                                      return content.toString();
                                    }
                                    if (first < 0 ||
                                        first + part >= book.spine.length)
                                      return null;
                                    return archiveRead(
                                      path,
                                      (a) =>
                                          html
                                              .parse(
                                                source(
                                                  a,
                                                  book.spine[first + part],
                                                ),
                                              )
                                              .body
                                              ?.text ??
                                          '',
                                    );
                                  },
                                );
                              },
                            ),
                          if (!loading && !failed)
                            IconButton(
                              tooltip: original ? '切换重排' : '切换原书样式',
                              icon: Icon(
                                original
                                    ? Icons.article
                                    : Icons.article_outlined,
                              ),
                              onPressed: () {
                                original = !original;
                                widget.db.prefer(
                                  'epubStyle',
                                  original ? '1' : '0',
                                );
                                open(resource, at: point);
                              },
                            ),
                          if (!loading && !failed)
                            IconButton(
                              icon: const Icon(Icons.text_fields),
                              onPressed: () async {
                                await prefs.settings(
                                  context,
                                  () {},
                                  epub: true,
                                );
                                if (mounted) {
                                  original = false;
                                  widget.db.prefer('epubStyle', '0');
                                  open(resource, at: point);
                                }
                              },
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
                          TextButton.icon(
                            onPressed: toc,
                            icon: const Icon(Icons.list),
                            label: Text(
                              current < 0
                                  ? '目录'
                                  : '目录  ${current + 1} / ${index!.spine.length}',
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
  );
}
