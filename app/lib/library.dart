import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';

import 'package:sqlite3/sqlite3.dart';

import 'reader_sync.dart';

class Book {
  final String id, title;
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
      if (_db.userVersion != 1) throw StateError('书库版本不兼容');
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
          }),
        ),
      );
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
      'INSERT INTO books VALUES(?,?,?,?,?,(SELECT COALESCE(MAX(touched),0)+1 FROM books))',
      [
        book.id,
        book.title,
        book.format.name,
        book.updated,
        jsonEncode(book.encode()['heads']),
      ],
    );
  }

  Future<Book> add(XFile picked) async {
    final dot = picked.name.lastIndexOf('.');
    if (dot < 0) throw const FormatException('请导入 TXT、EPUB 或 PDF');
    final format = BookFormat.values.byName(
      picked.name.substring(dot + 1).toLowerCase(),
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
      final book = match ?? Book(id, picked.name.substring(0, dot), format, 0);
      if (!await file(book).exists()) await temp.rename(file(book).path);
      if (match == null) {
        _insert(book);
        books.insert(0, book);
      }
      return book;
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<void> mark(Book b, String anchor, {bool resolve = false}) async {
    if (b.anchor == anchor && !resolve) return;
    final copy = Book.decode(b.encode());
    final progress = copy.history.save(
      device,
      anchor,
      resolveConflict: resolve,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    _db.execute(
      'UPDATE books SET updated=?, heads=?, touched=(SELECT MAX(touched)+1 FROM books) WHERE id=?',
      [now, jsonEncode(copy.encode()['heads']), b.id],
    );
    b.history.receive(progress);
    b.updated = now;
    books.remove(b);
    books.insert(0, b);
  }
}
