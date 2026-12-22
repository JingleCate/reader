import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';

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
  File get _catalog => File('${dir.path}/catalog.json');
  Future<void> load() async {
    await dir.create(recursive: true);
    if (!await _catalog.exists()) {
      final random = Random.secure();
      device = base64Url.encode(List.generate(16, (_) => random.nextInt(256)));
      await persist();
      return;
    }
    final data = jsonDecode(await _catalog.readAsString());
    device = data['device'];
    for (final row in data['books']) {
      books.add(Book.decode(row));
    }
  }

  Future<void> _pending = Future.value();
  Future<void> persist() {
    final snapshot = jsonEncode({
      'device': device,
      'books': books.map((b) => b.encode()).toList(),
    });
    final next = _pending.then((_) async {
      final temp = File('${_catalog.path}.new');
      await temp.writeAsString(snapshot, flush: true);
      await temp.rename(_catalog.path);
    });
    _pending = next.catchError((Object _) {});
    return next;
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
        books.insert(0, book);
        await persist();
      }
      return book;
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<void> mark(Book b, String anchor, {bool resolve = false}) {
    if (b.anchor == anchor && !resolve) return Future.value();
    b.history.save(device, anchor, resolveConflict: resolve);
    b.updated = DateTime.now().millisecondsSinceEpoch;
    books.remove(b);
    books.insert(0, b);
    return persist();
  }
}
