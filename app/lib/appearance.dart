import 'package:forui/forui.dart' as f;
import 'pages.dart' show bodySpan;
import 'glass.dart';

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'library.dart';

class Appearance {
  final Library db;
  // All reader routes and the settings screen share one live set per library.
  static final _shared = Expando<Appearance>();
  factory Appearance(Library db) => _shared[db] ??= Appearance._(db);
  Appearance._(this.db);
  static void afterRestore(Library db) => _shared[db] = null;
  final _saved = <String, String>{};
  static const channel = MethodChannel('qiye/controls');
  static const papers = [
    0xfffaf8f1,
    0xfff3e4c5,
    0xffdce9db,
    0xff1d2423,
    0xff000000,
  ];
  static const names = ['纸白', '浅杏', '青瓷', '夜读', '纯黑'];
  static const modes = ['滚动', '覆盖', '平移', '无动画'];
  late String mode = db.pref('turn', '滚动');
  late int theme = int.parse(db.pref('paper', '0'));
  late double size = number('size', 19),
      line = number('line', 1.8),
      spacing = number('spacing', .5),
      margin = number('margin', 20),
      light = number('brightness', -1);
  late String font = db.pref('face', '系统');
  late bool indent = db.pref('indent', '1') == '1',
      header = db.pref('header', '1') == '1',
      footer = db.pref('footer', '1') == '1';
  late int weight =
      (number('weight', db.pref('bold', '0') == '1' ? 600 : 400) / 100)
          .round()
          .clamp(3, 8) *
      100;
  bool get bold => weight >= 600;
  set bold(bool value) => weight = value ? 600 : 400;
  late double vertical = number('vertical', 16);
  late double gap = number(
    'paragraphGap',
    db.pref('gap', '0') == '1' ? 16 : 0,
  ).clamp(0.0, 32.0).toDouble();
  TextAlign get alignment => TextAlign.justify;
  static double rounded(double n) => double.parse(n.toStringAsFixed(2));
  static String decimal(double n) =>
      rounded(n).toString().replaceFirst(RegExp(r'\.0$'), '');
  late bool volume = db.pref('volume', '0') == '1';
  late String zone = db.pref('zone', '左退右进');
  double number(String key, double value) =>
      rounded(double.tryParse(db.pref(key, ' ')) ?? value);
  Widget systemBars(Widget child) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: (theme >= 3 ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
        .copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
          systemStatusBarContrastEnforced: false,
        ),
    child: ColoredBox(color: paper, child: child),
  );
  Color get paper => Color(papers[theme]);
  Color get ink =>
      theme >= 3 ? const Color(0xffd1d6d0) : const Color(0xff272b26);
  bool get paged => mode != '滚动';
  String? get family => font == '系统'
      ? null
      : font == '宋体'
      ? 'serif'
      : font == '等宽'
      ? 'monospace'
      : font;
  TextStyle get style => TextStyle(
    fontFamily: family,
    fontWeight: FontWeight.values[weight ~/ 100 - 1],
    fontSize: size,
    height: line,
    letterSpacing: spacing,
    color: ink,
  );
  Future<void> loadFont() async {
    if (!font.startsWith('本地')) return;
    final requested = font;
    final file = File('${db.dir.path}/$font');
    try {
      final loader = FontLoader(font)
        ..addFont(file.readAsBytes().then((b) => ByteData.sublistView(b)));
      await loader.load();
    } catch (_) {
      if (font == requested) {
        font = '系统';
        save();
      }
    }
  }

  void save() {
    final settings = {
      'indent': indent ? 1 : 0,
      'paragraphGap': gap,
      'weight': weight,

      'vertical': vertical,
      'header': header ? 1 : 0,
      'footer': footer ? 1 : 0,
      'size': size,
      'line': line,
      'spacing': spacing,
      'margin': margin,
      'brightness': light,
      'turn': mode,
      'paper': theme,
      'face': font,
      'volume': volume ? 1 : 0,
      'zone': zone,
    };
    for (final e in settings.entries) {
      final value = e.value.toString();
      if (_saved[e.key] == value) continue;
      if (db.pref(e.key, '') != value) db.prefer(e.key, value);
      _saved[e.key] = value;
    }
  }

  void bind(Future<void> Function(int) turn) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'page') await turn(call.arguments as int);
    });
    update();
  }

  void update() =>
      channel.invokeMethod<void>('set', {'volume': volume, 'light': light});
  void release() {
    channel.setMethodCallHandler(null);
    channel.invokeMethod<void>('set', {'volume': false, 'light': -1.0});
  }

  int tap(double x) {
    if (x >= .33 && x <= .67) return 0;
    if (zone == '仅手势') return 2;
    if (zone == '两侧前进') return 1;
    return (x < .33 ? -1 : 1) * (zone == '左进右退' ? -1 : 1);
  }

  Future<void> settings(
    BuildContext context,
    VoidCallback preview, {
    bool reading = true,
  }) async {
    await qiyeSheet<void>(
      sheetTheme: reading ? paperTheme(theme >= 3) : null,
      barrierColor: reading ? qiyeBarrier : settingsBarrier,
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          void apply(VoidCallback edit) {
            refresh(edit);
            save();
            preview();
          }

          Widget range(
            String title,
            double value,
            double min,
            double max,
            int divisions,
            ValueChanged<double> change,
          ) => Row(
            children: [
              SizedBox(width: 64, child: Text(title)),
              Expanded(
                child: Slider(
                  value: value.clamp(min, max).toDouble(),
                  min: min,
                  max: max,
                  divisions: divisions,
                  onChanged: (v) {
                    refresh(() => change(rounded(v)));
                    preview();
                  },
                  onChangeEnd: (_) => save(),
                ),
              ),
              SizedBox(width: 50, child: Text(decimal(value))),
            ],
          );
          return SizedBox(
            height: MediaQuery.sizeOf(ctx).height * .68,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 30),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '更多排版设置',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 21,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('完成'),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final p in [
                      ('紧凑', 17.0, 1.5, 14.0),
                      ('舒展', 20.0, 1.85, 22.0),
                      ('大字', 25.0, 1.8, 18.0),
                    ])
                      ActionChip(
                        label: Text(p.$1),
                        onPressed: () => apply(() {
                          size = p.$2;
                          line = p.$3;
                          margin = p.$4;
                        }),
                      ),
                    TextButton(
                      onPressed: () => apply(() {
                        size = 19;
                        line = 1.8;
                        margin = 20;
                        vertical = 16;
                        spacing = .5;
                        indent = true;
                        bold = false;
                        gap = 0;
                        header = footer = true;
                        font = '系统';
                      }),
                      child: const Text('重置排版'),
                    ),
                  ],
                ),
                Card(
                  elevation: 0,
                  color: paper,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, line) in [
                          '天色渐暗，水面浮起一层薄雾。',
                          '岸边的灯火一盏接一盏亮了起来。',
                        ].indexed)
                          Padding(
                            padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
                            child: Text.rich(
                              bodySpan(
                                (indent ? '\u2060　　' : '') + line,
                                style,
                                gap,
                              ),
                              textAlign: alignment,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                range('段间距', gap, 0, 32, 32, (v) => gap = v),
                range(
                  '字重',
                  weight.toDouble(),
                  300,
                  800,
                  5,
                  (v) => weight = v.round(),
                ),
                range('字距', spacing, 0, 3, 12, (v) => spacing = v),
                range('上下留白', vertical, 4, 36, 16, (v) => vertical = v),
                for (final item in <(String, bool, ValueChanged<bool>)>[
                  ('首行缩进两字', indent, (v) => indent = v),

                  ('显示页眉', header, (v) => header = v),
                  ('显示页脚', footer, (v) => footer = v),
                ])
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.$1),
                    value: item.$2,
                    onChanged: (v) => apply(() => item.$3(v)),
                  ),
                TextButton(
                  onPressed: () async {
                    final file = await openFile(
                      acceptedTypeGroups: [
                        const XTypeGroup(
                          label: '字体',
                          extensions: ['ttf', 'otf'],
                          mimeTypes: ['*/*'],
                        ),
                      ],
                    );
                    if (file == null || !ctx.mounted) return;
                    if (!RegExp(
                      r'\.(ttf|otf)$',
                      caseSensitive: false,
                    ).hasMatch(file.name))
                      return;
                    final key = '本地${DateTime.now().millisecondsSinceEpoch}';
                    await file.saveTo('${db.dir.path}/$key');
                    font = key;
                    await loadFont();
                    if (font == key) {
                      db.prefer('localFace', key);
                      save();
                    }
                    if (ctx.mounted) apply(() {});
                  },
                  child: const Text('导入本地字体'),
                ),
              ],
            ),
          );
        },
      ),
    );
    save();
  }

  Future<void> panel(
    BuildContext context,
    String title,
    VoidCallback preview, {
    bool reading = false,
  }) async {
    final lightPanel = title == '纸张与亮度', typePanel = title == '字体与排版';
    final advanced = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      elevation: 0,
      useSafeArea: true,
      isScrollControlled: true,
      barrierColor: reading ? qiyeBarrier : settingsBarrier,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, rebuild) {
          void apply(VoidCallback fn) {
            rebuild(fn);
            save();
            preview();
          }

          Widget step(
            String label,
            double value,
            double low,
            double high,
            double inc,
            ValueChanged<double> change,
          ) {
            void move(int d) => apply(
              () => change(
                double.parse(
                  (value + inc * d).clamp(low, high).toStringAsFixed(2),
                ),
              ),
            );
            return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Expanded(child: Text(label)),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      color: const Color(0x19838f89),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          onPressed: value <= low ? null : () => move(-1),
                          icon: const Icon(f.FLucideIcons.minus, size: 18),
                        ),
                        SizedBox(
                          width: 58,
                          child: Text(
                            decimal(value),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        IconButton(
                          onPressed: value >= high ? null : () => move(1),
                          icon: const Icon(f.FLucideIcons.plus, size: 18),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }

          Widget chips(
            List<String> choices,
            String selected,
            ValueChanged<String> change,
          ) =>
              choices.length <= 3 &&
                  MediaQuery.textScalerOf(ctx).scale(14) <= 18 &&
                  choices.contains(selected)
              ? GlassTabs(
                  choices,
                  choices.indexOf(selected),
                  (i) => apply(() => change(choices[i])),
                )
              : Wrap(
                  spacing: 6,
                  children: [
                    for (final v in choices)
                      ChoiceChip(
                        showCheckmark: false,
                        label: Text(v.startsWith('本地') ? '本地字体' : v),
                        selected: selected == v,
                        onSelected: (_) => apply(() => change(v)),
                      ),
                  ],
                );
          return Theme(
            data: paperTheme(
              reading
                  ? theme >= 3
                  : Theme.of(ctx).brightness == Brightness.dark,
            ),
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Frost(
                radius: 30,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(ctx).height * .62,
                  ),
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(20, 9, 20, 16),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 19,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('完成'),
                          ),
                        ],
                      ),
                      if (typePanel) ...[
                        const SizedBox(height: 6),
                        chips(
                          [
                            '系统',
                            '宋体',
                            '等宽',
                            if (db.pref('localFace', '').isNotEmpty)
                              db.pref('localFace', ''),
                          ],
                          font,
                          (v) {
                            font = v;
                            loadFont().then((_) {
                              if (ctx.mounted) preview();
                            });
                          },
                        ),
                        step('字号', size, 14, 32, 1, (v) => size = v),
                        step('行距', line, 1.2, 2.6, .05, (v) => line = v),
                        step('页边距', margin, 8, 40, 1, (v) => margin = v),
                        const SizedBox(height: 6),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('更多排版设置'),
                          trailing: const Icon(f.FLucideIcons.chevronRight),
                          onTap: () => Navigator.pop(ctx, true),
                        ),
                      ] else if (lightPanel) ...[
                        Row(
                          children: [
                            const Icon(f.FLucideIcons.sunDim),
                            Expanded(
                              child: Slider(
                                value: light < 0 ? .5 : light,
                                min: .03,
                                onChanged: light < 0
                                    ? null
                                    : (v) {
                                        rebuild(() => light = rounded(v));
                                        if (reading) update();
                                        preview();
                                      },
                                onChangeEnd: (_) => save(),
                              ),
                            ),
                            const Icon(f.FLucideIcons.sun),
                          ],
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('跟随系统亮度'),
                          value: light < 0,
                          onChanged: (v) => apply(() {
                            light = v ? -1 : .5;
                            if (reading) update();
                          }),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < names.length; i++)
                              Expanded(
                                child: InkWell(
                                  onTap: () => apply(() => theme = i),
                                  child: Column(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: Color(papers[i]),
                                        child: theme == i
                                            ? Icon(
                                                f.FLucideIcons.check,
                                                color: ink,
                                              )
                                            : null,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        names[i],
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ] else ...[
                        chips(modes, mode, (v) => mode = v),
                        const SizedBox(height: 12),
                        const Text('点击区域'),
                        chips(
                          ['左退右进', '两侧前进', '左进右退', '仅手势'],
                          zone,
                          (v) => zone = v,
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('音量键翻页'),
                          value: volume,
                          onChanged: (v) => apply(() {
                            volume = v;
                            if (reading) update();
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    save();
    if (advanced == true && context.mounted)
      await settings(context, preview, reading: reading);
  }
}

Widget readerLine(
  String left,
  String right,
  Appearance prefs,
  bool top,
  bool hidden,
) {
  final style = TextStyle(color: prefs.ink.withAlpha(162), fontSize: 12);
  return Opacity(
    opacity: hidden ? 0 : 1,
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        prefs.margin,
        top ? 10 : 4,
        prefs.margin,
        top ? 4 : 10,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              left,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          const SizedBox(width: 12),
          Text(right, style: style),
        ],
      ),
    ),
  );
}
