part of 'library.dart';

const _documents = MethodChannel('qiye/files');
typedef BookSource = ({String uri, String grant, int size});

class ImportReport {
  int added = 0, existing = 0;
  final failures = <String>[];
  String get summary => '新增 $added 本，已有 $existing 本，失败 ${failures.length} 本';
}

extension Documents on Library {
  BookSource? source(Book b) => _sources[b.id];
  bool available(Book b) => source(b) != null || file(b).existsSync();

  Future<void> _release(String grant) async {
    if (_sources.values.any((s) => s.grant == grant)) return;
    try {
      await _documents.invokeMethod('releaseDocument', grant);
    } on PlatformException {
      /* Already revoked. */
    }
  }

  Future<void> unlink(Book b) async {
    final old = source(b);
    if (old == null) return;
    _db.execute('DELETE FROM sources WHERE id=?', [b.id]);
    _sources.remove(b.id);
    await _release(old.grant);
  }

  Future<ImportReport> importDocuments(
    List<dynamic> rows, {
    required bool reference,
    required Future<void> Function(Book, String) metadata,
    String folder = '',
    void Function(int, int)? progress,
  }) async {
    final report = ImportReport();
    final known = {for (final b in books) b.id: b};
    for (final row in rows) {
      final name = row['name'] as String? ?? '未知文件';
      File? tmp;
      String? grant;
      try {
        if (row['error'] != null) throw FormatException(row['error']);
        final dot = name.lastIndexOf('.');
        final format = dot < 0
            ? null
            : BookFormat.values
                  .where((f) => f.name == name.substring(dot + 1).toLowerCase())
                  .firstOrNull;
        if (format == null) throw const FormatException('仅支持 TXT、EPUB、PDF');
        final uri = row['uri'] as String;
        grant = row['grant'] as String;
        if (!reference || format != BookFormat.txt)
          tmp = File('${dir.path}/import.part');
        final info = (await _documents
            .invokeMapMethod<String, dynamic>('inspectDocument', {
              'uri': uri,
              'grant': grant,
              'reference': reference,
              'target': tmp?.path,
              'text': format == BookFormat.txt,
            }))!;
        final id = info['id'] as String;
        if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(id))
          throw const FormatException('文件校验失败');
        final size = info['size'] as int;
        if (size <= 0) throw const FormatException('空文件');
        final prior = known[id];
        final book = prior ?? Book(id, name.substring(0, dot), format, 0);
        if (book.format != format) throw const FormatException('同一文件已使用其他格式导入');
        final dest = file(book);
        final old = source(book);
        // Never discard a working local copy when importing a duplicate link.
        final link = reference && (old != null || !await dest.exists());
        if (!reference && !await dest.exists()) await tmp!.rename(dest.path);
        if (prior == null) {
          book.group = folder;
          book.originalName = book.title;
          book.fileName = name;
        }
        final hidden = book.hidden;
        _db.execute('BEGIN IMMEDIATE');
        try {
          if (prior == null) _insert(book);
          book.hidden = false;
          edit(book);
          if (link) {
            _db.execute('INSERT OR REPLACE INTO sources VALUES (?,?,?,?)', [
              id,
              uri,
              grant,
              size,
            ]);
          } else {
            _db.execute('DELETE FROM sources WHERE id=?', [id]);
          }
          _db.execute('COMMIT');
        } catch (_) {
          book.hidden = hidden;
          _db.execute('ROLLBACK');
          rethrow;
        }
        if (link) {
          _sources[id] = (uri: uri, grant: grant, size: size);
        } else {
          _sources.remove(id);
        }
        if (prior == null) {
          known[id] = book;
          books.insert(0, book);
          report.added++;
          try {
            if (link && tmp != null) await tmp.rename(dest.path);
            await metadata(book, info['opening'] as String? ?? '');
          } catch (_) {
            /* Missing metadata does not invalidate the book. */
          } finally {
            if (link) await clearSession(book);
          }
        } else {
          report.existing++;
        }
        if (old != null && old.grant != grant) await _release(old.grant);
        if (!reference && old != null && old.grant == grant)
          await _release(grant);
      } catch (e) {
        final reason = e is FormatException
            ? e.message
            : e is PlatformException &&
                  ['空文件', '无法长期授权，请使用复制导入'].contains(e.message)
            ? e.message
            : e.toString().contains('ENOSPC')
            ? '存储空间不足'
            : '读取失败，请检查权限或文件';
        report.failures.add('$name · $reason');
      } finally {
        if (reference && grant != null) await _release(grant);
        try {
          if (tmp != null && await tmp.exists()) await tmp.delete();
        } on FileSystemException {}
        progress?.call(
          report.added + report.existing + report.failures.length,
          rows.length,
        );
      }
    }
    return report;
  }

  // Readers need seekable file paths. Only materialize the active title.
  Future<void> prepare(Book b) async {
    final s = source(b);
    if (s == null) {
      if (!await file(b).exists()) throw const FormatException('书籍副本缺失，请重新导入');
      return;
    }
    try {
      final info = await _documents.invokeMapMethod<String, dynamic>(
        'inspectDocument',
        {
          'uri': s.uri,
          'grant': s.grant,
          'reference': false,
          'target': file(b).path,
        },
      );
      if (info?['id'] != b.id) throw const FormatException('原文件内容已改变，请重新导入');
    } catch (_) {
      await clearSession(b);
      rethrow;
    }
  }

  Future<void> clearSession(Book b) async {
    if (source(b) == null) return;
    for (final suffix in ['', '.utf8', '.utf8.part', '.index']) {
      final f = File(file(b).path + suffix);
      try {
        if (await f.exists()) await f.delete();
      } on FileSystemException {}
    }
  }
}
