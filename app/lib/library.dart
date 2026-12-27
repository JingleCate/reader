import 'package:flutter/services.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';

import 'package:sqlite3/sqlite3.dart';

import 'reader_sync.dart';

part 'backup.dart';
part 'documents.dart';

class Book {
  String get sourceName => fileName.isNotEmpty
      ? fileName
      : originalName.isEmpty
      ? '未记录'
      : '$originalName.${format.name}';
  final String id;
  String title;
  String author = '',
      group = '',
      category = '',
      originalName = '',
      fileName = '',
      description = '',
      cover = '',
      encoding = '自动',
      rule = '';
  bool hidden = false;
  int progress = 0;
  Map<String, dynamic> details() => {
    'author': author,
    'category': category,
    'originalName': originalName,
    'fileName': fileName,
    'group': group,
    'description': description,
    'cover': cover,
    'encoding': encoding,
    'rule': rule,
    'hidden': hidden,
    'percent': progress,
  };
  void apply(Map<String, dynamic> m) {
    originalName = m['originalName'] ?? '';
    fileName = m['fileName'] ?? '';
    category = m['category'] ?? '';
    author = m['author'] ?? '';
    group = m['group'] ?? '';
    description = m['description'] ?? '';
    cover = m['cover'] ?? '';
    encoding = m['encoding'] ?? '自动';
    rule = m['rule'] ?? '';
    hidden = m['hidden'] ?? false;
    progress = m['percent'] ?? 0;
  }

  final BookFormat format;
  final ReadingHistory history;
  int updated;
  Book(this.id, this.title, this.format, this.updated)
    : history = ReadingHistory(id, format);

  String get anchor => history.heads.isEmpty ? '' : history.heads.first.anchor;

  factory Book.decode(Map<String, dynamic> json) {
    final book = Book(
      json['id'],
      json['title'],
      BookFormat.values.byName(json['format']),
      json['updated'],
    );
    for (final p in json['heads']) {
      book.history.receive(Progress.fromJson(p));
    }
    return book;
  }

  Map<String, dynamic> encode() => {
    'id': id,
    'format': format.name,
    'title': title,
    'updated': updated,
    'heads': history.heads.map((p) => p.toJson()).toList(),
  };
}

class Library {
  final Directory dir;
  final List<Book> books = [];
  final _sources = <String, BookSource>{};
  late final String device;
  Library(this.dir);
  File file(Book b) => File('${dir.path}/${b.id}.${b.format.name}');

  late final Database _db;
  void close() => _db.close();

  Future<void> load() async {
    await dir.create(recursive: true);
    _db = sqlite3.open('${dir.path}/library.sqlite');
    try {
      if (_db.userVersion == 0) await _initialize();
      if (_db.userVersion == 1) {
        _db.execute('BEGIN IMMEDIATE');
        try {
          _db.execute(
            "ALTER TABLE books ADD COLUMN details TEXT NOT NULL DEFAULT '{}'",
          );
          _db.execute(
            'CREATE TABLE preferences(name TEXT PRIMARY KEY,value TEXT NOT NULL)',
          );
          _db.userVersion = 2;
          _db.execute('COMMIT');
        } catch (_) {
          _db.execute('ROLLBACK');
          rethrow;
        }
      }
      if (_db.userVersion != 2) throw StateError('书库版本不兼容');
      device =
          _db.select('SELECT device FROM identity_record').single['device']
              as String;
      final rows = _db.select('SELECT * FROM books ORDER BY touched DESC');
      books.addAll(
        rows.map(
          (row) => Book.decode({
            'id': row['id'],
            'title': row['title'],
            'format': row['format'],
            'updated': row['updated'],
            'heads': jsonDecode(row['heads'] as String),
          })..apply(jsonDecode(row['details'] as String)),
        ),
      );

      _db.execute(
        'CREATE TABLE IF NOT EXISTS sources(id TEXT PRIMARY KEY, uri TEXT NOT NULL, grantUri TEXT NOT NULL, bytes INTEGER NOT NULL)',
      );
      for (final r in _db.select('SELECT * FROM sources')) {
        _sources[r['id'] as String] = (
          uri: r['uri'] as String,
          grant: r['grantUri'] as String,
          size: r['bytes'] as int,
        );
      }
      // Older versions kept the last position for removed books.
      final removed = books.where(
        (b) =>
            b.hidden &&
            (b.updated != 0 || b.progress != 0 || b.history.heads.isNotEmpty),
      );
      if (removed.isNotEmpty) organize(removed, hide: true);
      for (final b in books.where((b) => source(b) != null)) {
        await clearSession(b);
      }
    } catch (_) {
      _db.close();
      rethrow;
    }
  }

  Future<void> _initialize() async {
    final old = File('${dir.path}/catalog.json');
    final Map<String, dynamic>? legacy = await old.exists()
        ? jsonDecode(await old.readAsString()) as Map<String, dynamic>
        : null;
    final random = Random.secure();
    final id = legacy == null
        ? base64Url.encode(List.generate(16, (_) => random.nextInt(256)))
        : legacy['device'] as String;
    _db.execute('BEGIN IMMEDIATE');
    try {
      _db.execute('CREATE TABLE identity_record(device TEXT NOT NULL)');
      _db.execute('INSERT INTO identity_record VALUES (?)', [id]);
      _db.execute(
        'CREATE TABLE books(id TEXT PRIMARY KEY, title TEXT NOT NULL, format TEXT NOT NULL, updated INTEGER NOT NULL, heads TEXT NOT NULL, touched INTEGER UNIQUE NOT NULL)',
      );
      if (legacy != null) {
        for (final row in (legacy['books'] as List).reversed) {
          final book = Book.decode(row);
          if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(book.id))
            throw const FormatException('无效的书籍标识');
          _insert(book);
        }
      }
      _db.userVersion = 1;
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _insert(Book book) {
    _db.execute(
      'INSERT INTO books(id,title,format,updated,heads,touched) VALUES(?,?,?,?,?,(SELECT COALESCE(MAX(touched),0)+1 FROM books))',
      [
        book.id,
        book.title,
        book.format.name,
        book.updated,
        jsonEncode(book.encode()['heads']),
      ],
    );
  }

  String get importMode => pref('storage', '复制到应用内');

  String pref(String name, String fallback) =>
      _db.select('SELECT value FROM preferences WHERE name=?', [
            name,
          ]).firstOrNull?['value']
          as String? ??
      fallback;
  void prefer(String name, String value) => _db.execute(
    'INSERT OR REPLACE INTO preferences VALUES(?,?)',
    [name, value],
  );
  void edit(Book b) => _db.execute(
    'UPDATE books SET title=?,details=? WHERE id=?',
    [b.title, jsonEncode(b.details()), b.id],
  );
  void saveFolders(
    Set<String> paths,
    Map<Book, String> changes,
    Map<String, int> colors,
  ) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      prefer('folders', jsonEncode(paths.toList()));
      prefer('folderColors', jsonEncode(colors));
      for (final e in changes.entries) {
        _db.execute('UPDATE books SET details=? WHERE id=?', [
          jsonEncode({...e.key.details(), 'group': e.value}),
          e.key.id,
        ]);
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    for (final e in changes.entries) {
      e.key.group = e.value;
    }
  }

  void organize(
    Iterable<Book> selection, {
    String? group,
    String? category,
    bool hide = false,
  }) {
    final rows = selection.toList();
    _db.execute('BEGIN IMMEDIATE');
    try {
      for (final b in rows) {
        if (hide) {
          _db.execute("UPDATE books SET updated=0, heads='[]' WHERE id=?", [
            b.id,
          ]);
          _db.execute('DELETE FROM preferences WHERE name IN (?,?)', [
            'chapter:' + b.id,
            'pdf:' + b.id,
          ]);
        }
        _db.execute('UPDATE books SET details=? WHERE id=?', [
          jsonEncode({
            ...b.details(),
            'group': group ?? b.group,
            'category': category ?? b.category,
            'hidden': hide,
            if (hide) 'percent': 0,
          }),
          b.id,
        ]);
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    for (final b in rows) {
      b.category = category ?? b.category;
      b.group = group ?? b.group;
      b.hidden = hide;
      if (hide) {
        b.history.reset();
        b.updated = b.progress = 0;
      }
    }
  }

  Future<void> removeCopies(List<Book> rows) async {
    organize(rows, hide: true);
    for (final b in rows) {
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(b.id))
        throw const FormatException('无效书籍');
      final path = file(b).path;
      for (final f in [
        file(b),
        File('$path.cover'),
        File('$path.utf8'),
        File('$path.index'),
      ]) {
        if (await f.exists()) await f.delete();
      }
      await unlink(b);
      b.cover = '';
      edit(b);
    }
  }

  Future<Book> add(XFile picked, {String? nameOverride}) async {
    final filename = (nameOverride ?? picked.name).split(RegExp(r'[/\\]')).last;
    final dot = filename.lastIndexOf('.');
    if (dot < 0) throw const FormatException('请导入 TXT、EPUB 或 PDF');
    final format = BookFormat.values.byName(
      filename.substring(dot + 1).toLowerCase(),
    );
    final temp = File('${dir.path}/import.part');
    try {
      final sink = temp.openWrite();
      try {
        await sink.addStream(picked.openRead());
      } finally {
        await sink.close();
      }
      if (await temp.length() == 0) throw const FormatException('文件为空');
      final id = (await sha256.bind(temp.openRead()).first).toString();
      final match = books.where((b) => b.id == id).firstOrNull;
      final book = match ?? Book(id, filename.substring(0, dot), format, 0);
      if (!await file(book).exists()) await temp.rename(file(book).path);
      if (source(book) != null) await unlink(book);
      if (match == null) {
        book.originalName = book.title;
        book.fileName = filename;
        _insert(book);
        edit(book);
        books.insert(0, book);
      } else if (match.hidden) {
        organize([match]);
      }
      return book;
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<void> mark(Book b, String anchor, {bool resolve = false}) async {
    if (b.hidden || (b.anchor == anchor && !resolve)) return;
    final copy = Book.decode(b.encode());
    final progress = copy.history.save(
      device,
      anchor,
      resolveConflict: resolve,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    _db.execute(
      'UPDATE books SET updated=?, heads=?, details=?, touched=(SELECT MAX(touched)+1 FROM books) WHERE id=?',
      [now, jsonEncode(copy.encode()['heads']), jsonEncode(b.details()), b.id],
    );
    b.history.receive(progress);
    b.updated = now;
    books.remove(b);
    books.insert(0, b);
  }
}
