import 'dart:io';
import 'dart:convert';

import '../lib/novel.dart';

void check(bool ok, String name) {
  if (!ok) throw StateError(name);
}

Future<void> main() async {
  final root = await Directory.systemTemp.createTemp('qiye');
  try {
    final file = File('${root.path}/book.utf8');
    final sink = file.openWrite();
    for (int i = 1; i <= 10000; i++) {
      sink.writeln('第$i章 夜航');
      sink.writeln('星河🌙流转。' * 120);
      if (i == 7291) sink.writeln('唯一的锚点');
    }
    await sink.close();
    final timer = Stopwatch()..start();
    final toc = await cachedIndex((file.path, ''));
    check(toc.length == 10000, 'headings');
    check((await cachedIndex((file.path, ''))).length == 10000, 'cache');
    final hit = (await searchNovel((file.path, '唯一的锚点'))).single;
    final i = chapterAt(toc, hit.byte);
    check(i == 7290, 'search location');
    final text = await readText(file.path, toc[i]);
    final offset = offsetAt(text, hit.byte - toc[i].start);
    check(text.substring(offset).startsWith('唯一的锚点'), 'restore');
    check(bytesAt(text, offset) + toc[i].start == hit.byte, 'byte offset');
    print(
      'OK: ${await file.length()} bytes, 10000 chapters, cache, search and restore ${timer.elapsedMilliseconds}ms',
    );
    await file.writeAsString('序言\n卷一\n第一章\n卷二\n');
    check((await cachedIndex((file.path, r'^卷'))).length == 3, 'custom');
    await file.writeAsString('a' * 65535 + '跨块🌙' + '文' * 48000);
    final sections = await indexText(file.path);
    final rejoined = (await Future.wait(
      sections.map((s) => readText(file.path, s)),
    )).join();
    check(rejoined == await file.readAsString(), 'chunk reassembly');
    check(
      (await searchNovel((file.path, '跨块🌙'))).single.byte == 65535,
      'boundary',
    );
    check((await searchNovel((file.path, '文'))).length == 200, 'bounded');
    check(
      utf8
          .decode(utf8.encode(rejoined).sublist(bytesAt(rejoined, 65535)))
          .startsWith('跨块'),
      'offset',
    );
    print('OK: custom rules, UTF-8 splits, bounded results, boundary search');
  } finally {
    await root.delete(recursive: true);
  }
}
