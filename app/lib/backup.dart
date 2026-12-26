part of 'library.dart';

// Length-prefixed JSON catalog followed by uncompressed files. File names
// are generated from validated identifiers and never read from archive paths.
extension LocalBackup on Library {
  Future<void> exportTo(File destination) async {
    final rows = <Map<String, dynamic>>[];
    final payload = <File>[];
    final links = <String, Book>{};
    Future<Map<String, dynamic>> describe(File f) async {
      payload.add(f);
      return {
        'length': await f.length(),
        'sha': (await sha256.bind(f.openRead()).first).toString(),
      };
    }

    for (final book in books) {
      final src = source(book);
      if (src == null && !await file(book).exists()) continue;
      if (src != null) {
        payload.add(file(book));
        links[file(book).path] = book;
      }
      final cover = File('${file(book).path}.cover');
      rows.add({
        ...book.encode(),
        'details': book.details()..remove('cover'),
        'book': src == null
            ? await describe(file(book))
            : {'length': src.size, 'sha': book.id},
        if (book.cover.isNotEmpty && await cover.exists())
          'cover': await describe(cover),
      });
    }
    final settings = {
      for (final r in _db.select('SELECT name,value FROM preferences'))
        r['name'] as String: r['value'] as String,
    };
    final font = settings['localFace'] ?? '';
    final face = File('${dir.path}/$font');
    final head = utf8.encode(
      jsonEncode({
        'version': 1,
        'books': rows,
        'settings': settings,
        if (RegExp(r'^本地[0-9]+$').hasMatch(font) && await face.exists())
          'font': await describe(face),
      }),
    );
    if (head.length > 32 * 1024 * 1024) throw const FormatException('备份目录过大');
    final out = destination.openWrite();
    try {
      out.add(
        utf8.encode(
          'QIYE1${head.length.toRadixString(16).padLeft(8, "0")}${sha256.convert(head)}',
        ),
      );
      out.add(head);
      for (final f in payload) {
        final b = links[f.path];
        try {
          if (b != null) await prepare(b);
          await out.addStream(f.openRead());
        } finally {
          if (b != null) await clearSession(b);
        }
      }
    } finally {
      await out.close();
    }
  }

  Future<int> restoreFrom(File source) async {
    final temp = await dir.createTemp('recovery-');
    final staged = <(File, File)>[], added = <File>[];
    final incoming = <Book>[];
    final seen = <String>{};
    try {
      final size = await source.length();
      if (size < 77) throw const FormatException();
      final stamp = ascii.decode(
        await source
            .openRead(0, 77)
            .fold<List<int>>([], (a, b) => a..addAll(b)),
      );
      if (!stamp.startsWith('QIYE1')) throw const FormatException();
      int offset = 77 + int.parse(stamp.substring(5, 13), radix: 16);
      if (offset > size || offset > 32 * 1024 * 1024 + 77)
        throw const FormatException();
      final bytes = await source
          .openRead(77, offset)
          .fold<List<int>>([], (a, b) => a..addAll(b));
      if (sha256.convert(bytes).toString() != stamp.substring(13))
        throw const FormatException();
      final data = jsonDecode(utf8.decode(bytes)) as Map;
      if (data['version'] != 1) throw const FormatException();
      final settings = Map<String, String>.from(data['settings']);
      final fresh = books.isEmpty;
      Future<void> stage(Map record, File dest, bool use) async {
        final length = record['length'] as int;
        if (length <= 0 || offset + length > size)
          throw const FormatException();
        final entry = File('${temp.path}/${staged.length}');
        final end = offset + length;
        final digest = await sha256.bind(source.openRead(offset, end)).first;
        if (digest.toString() != record['sha']) throw const FormatException();
        if (use && !await dest.exists()) {
          await source.openRead(offset, end).pipe(entry.openWrite());
          staged.add((entry, dest));
        }
        offset = end;
      }

      for (final row in data['books'] as List) {
        final b = Book.decode(row)..apply(row['details']);
        b.cover = '';
        if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(b.id) ||
            !seen.add(b.id) ||
            row['book']['sha'] != b.id ||
            b.progress < 0 ||
            b.progress > 100)
          throw const FormatException();
        final existing = books.where((v) => v.id == b.id).firstOrNull;
        final use = existing == null;
        await stage(
          row['book'],
          file(existing ?? b),
          existing == null || this.source(existing) == null,
        );
        if (row['cover'] != null) {
          final cover = File('${file(b).path}.cover');
          await stage(row['cover'], cover, use);
          b.cover = cover.path;
        }
        if (use) incoming.add(b);
      }
      final font = settings['localFace'] ?? '';
      if (data['font'] != null) {
        if (!RegExp(r'^本地[0-9]+$').hasMatch(font))
          throw const FormatException();
        await stage(data['font'], File('${dir.path}/$font'), fresh);
      } else {
        settings.remove('localFace');
        if (settings['face']?.startsWith('本地') == true) settings.remove('face');
      }
      if (offset != size) throw const FormatException();
      validateSettings(settings);
      final ids = incoming.map((b) => b.id).toSet();
      for (final (entry, dest) in staged) {
        await entry.rename(dest.path);
        added.add(dest);
      }
      _db.execute('BEGIN IMMEDIATE');
      try {
        for (final b in incoming.reversed) {
          _insert(b);
          edit(b);
        }
        for (final e in settings.entries) {
          if (fresh || ids.contains(e.key.split(':').last))
            prefer(e.key, e.value);
        }
        _db.execute('COMMIT');
      } catch (_) {
        _db.execute('ROLLBACK');
        rethrow;
      }
      added.clear();
      books.addAll(incoming);
      return incoming.length;
    } finally {
      for (final f in added) {
        if (await f.exists()) await f.delete();
      }
      await temp.delete(recursive: true);
    }
  }
}

void validateSettings(Map<String, String> settings) {
  for (final e in settings.entries) {
    final v = e.value;
    if (e.key == 'folders') List<String>.from(jsonDecode(v));
    if (e.key == 'theme' && !['light', 'dark', 'system'].contains(v))
      throw const FormatException();
    if (e.key == 'paper' && !['0', '1', '2', '3', '4'].contains(v))
      throw const FormatException();
    if (e.key == 'face' &&
        !['系统', '宋体', '等宽'].contains(v) &&
        v != settings['localFace'])
      throw const FormatException();
    if (e.key == 'localFace' && !RegExp(r'^本地[0-9]+$').hasMatch(v))
      throw const FormatException();
    if (e.key.startsWith('time:')) {
      final entries = Map<String, int>.from(jsonDecode(v));
      if (entries.values.any((t) => t < 0)) throw const FormatException();
    }
    if (e.key.startsWith('marks:')) {
      for (final m in jsonDecode(v) as List) {
        final mark = Map<String, String>.from(m);
        if (!mark.keys.toSet().containsAll(['note', 'anchor', 'label']) ||
            mark['anchor']!.isEmpty)
          throw const FormatException();
      }
    }
    if (e.key.startsWith('pdf:')) List<num>.from(jsonDecode(v));
    final bounds = const {
      'size': (14, 32),
      'line': (1.2, 2.6),
      'spacing': (0, 3),
      'margin': (8, 40),
      'vertical': (4, 36),
      'paragraphGap': (0, 32),
      'brightness': (-1, 1),
    }[e.key];
    if (bounds != null) {
      final d = double.parse(v);
      if (!d.isFinite || d < bounds.$1 || d > bounds.$2)
        throw const FormatException();
    }
  }
}
