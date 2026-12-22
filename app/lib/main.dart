import 'dart:io';

import 'package:flutter/material.dart';

import 'package:path_provider/path_provider.dart';

import 'library.dart';
import 'shelf.dart';

void main() => runApp(const ReaderApp());

class ReaderApp extends StatelessWidget {
  const ReaderApp({super.key});
  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness mode) {
      final dark = mode == Brightness.dark;
      final paper = dark ? const Color(0xff191e1d) : const Color(0xfffaf9f5);
      return ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff22685a),
          brightness: mode,
        ).copyWith(surface: paper),
        scaffoldBackgroundColor: paper,
        appBarTheme: AppBarTheme(
          backgroundColor: paper,
          surfaceTintColor: Colors.transparent,
        ),
      );
    }

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '栖页',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: const Shelf(),
    );
  }
}

class Shelf extends StatefulWidget {
  const Shelf({super.key});
  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  Library? library;
  bool busy = false, failed = false;
  String query = '';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final root = await getApplicationSupportDirectory();
      final db = Library(Directory('${root.path}/library'));
      await db.load();
      if (mounted) {
        setState(() => library = db);
      } else {
        db.close();
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    library?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (library != null) return Bookshelf(library!);
    return Scaffold(
      body: Center(
        child: failed
            ? TextButton(onPressed: load, child: const Text('书架加载失败，点击重试'))
            : const CircularProgressIndicator(),
      ),
    );
  }
}
