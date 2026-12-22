import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'library.dart';

class Appearance {
  final Library db;
  Appearance(this.db);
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
  late bool volume = db.pref('volume', '0') == '1';
  late String zone = db.pref('zone', '左退右进');
  double number(String key, double value) =>
      double.tryParse(db.pref(key, ' ')) ?? value;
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
    fontSize: size,
    height: line,
    letterSpacing: spacing,
    color: ink,
  );
  Future<void> loadFont() async {
    if (!font.startsWith('本地')) return;
    final file = File('${db.dir.path}/$font');
    try {
      final loader = FontLoader(font)
        ..addFont(file.readAsBytes().then((b) => ByteData.sublistView(b)));
      await loader.load();
    } catch (_) {
      font = '系统';
    }
  }

  void save() {
    final settings = {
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
      db.prefer(e.key, e.value.toString());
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
    if (zone == '仅手势' || (x >= .33 && x <= .67)) return 0;
    if (zone == '两侧前进') return 1;
    return (x < .33 ? -1 : 1) * (zone == '左进右退' ? -1 : 1);
  }

  Future<void> settings(
    BuildContext context,
    VoidCallback preview, {
    bool epub = false,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          void apply(VoidCallback edit) {
            refresh(edit);
            preview();
          }

          Widget options(
            String label,
            List<String> items,
            String value,
            ValueChanged<String> change,
          ) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  for (final v in items)
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(v),
                      selected: value == v,
                      onSelected: (_) => apply(() => change(v)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          );
          Widget range(
            String title,
            double value,
            double min,
            double max,
            int divisions,
            ValueChanged<double> change,
          ) => Row(
            children: [
              Text(title),
              Expanded(
                child: Slider(
                  value: value.clamp(min, max).toDouble(),
                  min: min,
                  max: max,
                  divisions: divisions,
                  onChanged: (v) => apply(() => change(v)),
                ),
              ),
              SizedBox(
                width: 44,
                child: Text(value < 0 ? '自动' : value.toStringAsFixed(1)),
              ),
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
                        '阅读设置',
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
                  spacing: 10,
                  children: [
                    for (int i = 0; i < papers.length; i++)
                      Tooltip(
                        message: names[i],
                        child: GestureDetector(
                          onTap: () => apply(() => theme = i),
                          child: CircleAvatar(
                            backgroundColor: Color(papers[i]),
                            child: i == theme
                                ? Icon(Icons.check_rounded, color: ink)
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
                range('亮度', light, .03, 1, 32, (v) {
                  light = v;
                  update();
                }),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => apply(() {
                      light = -1;
                      update();
                    }),
                    child: const Text('跟随系统亮度'),
                  ),
                ),
                range('字号', size, 14, 32, 18, (v) => size = v),
                range('行距', line, 1.2, 2.6, 14, (v) => line = v),
                range('字距', spacing, 0, 3, 12, (v) => spacing = v),
                range('页边距', margin, 8, 40, 16, (v) => margin = v),
                options(
                  '字体',
                  [
                    '系统',
                    '宋体',
                    '等宽',
                    if (!epub && db.pref('localFace', '').isNotEmpty)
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
                if (!epub)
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
                      if (font == key) db.prefer('localFace', key);
                      if (ctx.mounted) apply(() {});
                    },
                    child: const Text('导入本地字体'),
                  ),
                if (!epub) options('翻页', modes, mode, (v) => mode = v),
                options(
                  '点击区域',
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
                    update();
                  }),
                ),
              ],
            ),
          );
        },
      ),
    );
    save();
  }
}
