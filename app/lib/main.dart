import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart' as f;

import 'dart:io';

import 'package:flutter/material.dart';

import 'package:path_provider/path_provider.dart';

import 'library.dart';
import 'shelf.dart';

// Forui 0.28 registers material_ui and cupertino_ui. Flutter SDK widgets
// still look up their own distinct Material and Cupertino resource types.
const readerDelegates = <LocalizationsDelegate<dynamic>>[
  ...f.FLocalizations.localizationsDelegates,
  ...GlobalMaterialLocalizations.delegates,
];

final themeMode = ValueNotifier(ThemeMode.system);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const ReaderApp());
}

class ReaderApp extends StatelessWidget {
  const ReaderApp({super.key});
  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness mode) {
      final dark = mode == Brightness.dark;
      final paper = dark ? const Color(0xff19191b) : const Color(0xffffffff);
      final accent = dark ? const Color(0xffededee) : const Color(0xff202023);
      return ThemeData(
        splashFactory: InkSparkle.splashFactory,
        iconTheme: IconThemeData(
          size: 21,
          color: dark ? const Color(0xffededee) : const Color(0xff1c1c1e),
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
        ),
        bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: paper,
          surfaceTintColor: Colors.transparent,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: accent.withValues(alpha: .065),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderSide: BorderSide.none,
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        chipTheme: ChipThemeData(
          side: BorderSide.none,
          backgroundColor: accent.withValues(alpha: .05),
          selectedColor: accent.withValues(alpha: .17),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(100, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
            ),
          ),
        ),

        colorScheme:
            ColorScheme.fromSeed(
              seedColor: const Color(0xff202023),
              brightness: mode,
              dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
            ).copyWith(
              surface: paper,
              primary: accent,
              surfaceContainerLow: dark
                  ? const Color(0xff202022)
                  : const Color(0xfff5f5f7),
            ),
        scaffoldBackgroundColor: paper,
        appBarTheme: AppBarTheme(
          backgroundColor: paper,
          surfaceTintColor: Colors.transparent,
        ),
      );
    }

    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeMode,
      builder: (context, mode, _) => MaterialApp(
        themeMode: mode,
        localizationsDelegates: readerDelegates,
        supportedLocales: f.FLocalizations.supportedLocales,
        builder: (context, child) => f.FTheme(
          data: Theme.of(context).brightness == Brightness.dark
              ? f.FTheme.neutral.dark.touch
              : f.FTheme.neutral.light.touch,
          child: child!,
        ),
        debugShowCheckedModeBanner: false,
        title: '栖页',
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        home: const Shelf(),
      ),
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
      themeMode.value = ThemeMode.values.byName(db.pref("theme", "system"));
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
