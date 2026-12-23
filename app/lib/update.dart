import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:crypto/crypto.dart';

const currentVersion = '0.6.3';
const channel = MethodChannel('qiye/update');
bool newer(String tag, String installed) {
  List<int>? parts(String s) {
    final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$').firstMatch(s);
    if (m == null) return null;
    return [for (int i = 1; i <= 3; i++) int.parse(m[i]!)];
  }

  final a = parts(tag), b = parts(installed);
  if (a == null || b == null) return false;
  for (int i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});
  @override
  State<UpdateScreen> createState() => _UpdateState();
}

class _UpdateState extends State<UpdateScreen> with WidgetsBindingObserver {
  HttpClient? client;
  String tag = '', notes = '', url = '', digest = '', message = '正在检查更新…';
  int size = 0, received = 0;
  bool checking = false, loading = false, ready = false, permissions = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    check();
  }

  @override
  void dispose() {
    client?.close(force: true);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (permissions && state == AppLifecycleState.resumed) {
      permissions = false;
      install(ask: false);
    }
  }

  Future<HttpClientResponse> request(String address) async {
    final http = client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    final req = await http.getUrl(Uri.parse(address));
    req.headers.set('User-Agent', 'Qiye-Android');
    return req.close().timeout(const Duration(seconds: 24));
  }

  Future<void> check() async {
    setState(() {
      checking = true;
      message = '正在检查更新…';
    });
    try {
      final response = await request(
        'https://api.github.com/repos/JingleCate/reader/releases/latest',
      );
      if (response.statusCode == 404) {
        message = '暂无正式发布的版本';
        return;
      }
      if (response.statusCode != 200) throw const HttpException('检查失败');
      final json = jsonDecode(
        await utf8.decoder
            .bind(response)
            .timeout(const Duration(seconds: 18))
            .join(),
      );
      final version = json['tag_name'] as String;
      if (!newer(version, currentVersion)) {
        message = '已是最新版本';
        return;
      }
      final asset = (json['assets'] as List)
          .where(
            (e) => RegExp(
              r'^qiye[-_.a-z0-9]*arm64[-_.a-z0-9]*\.apk$',
              caseSensitive: false,
            ).hasMatch(e['name']),
          )
          .firstOrNull;
      if (asset == null) {
        message = '新版暂未提供 ARM64 安装包';
        return;
      }
      final link = asset['browser_download_url'] as String;
      if (!link.startsWith(
        'https://github.com/JingleCate/reader/releases/download/',
      ))
        throw const FormatException();
      digest = (asset['digest'] ?? '').toString().replaceFirst('sha256:', '');
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
        message = '发布包缺少校验信息';
        return;
      }
      size = asset['size'];
      if (size <= 0 || size > 300 * 1024 * 1024) throw const FormatException();
      url = link;
      tag = version;
      notes = json['body'] ?? '';
      message = '发现新版本';
      final file = await apk();
      if (await file.exists() && await file.length() == size)
        await verify(file);
    } catch (_) {
      message = '检查失败，请检查网络后重试';
    } finally {
      client?.close(force: true);
      if (mounted) setState(() => checking = false);
    }
  }

  Future<File> apk() async =>
      File((await getTemporaryDirectory()).path + '/updates/qiye.apk');
  Future<void> verify(File file) async {
    if (await file.length() != size ||
        (await sha256.bind(file.openRead()).first).toString() != digest) {
      await file.delete();
      message = '文件校验失败，请重新下载';
      return;
    }
    try {
      await channel.invokeMethod('verify');
      ready = true;
      message = '文件与签名校验通过';
    } on PlatformException catch (e) {
      message = e.message ?? '安装包不兼容';
      url = '';
    }
  }

  Future<void> download() async {
    setState(() {
      loading = true;
      received = 0;
      message = '正在下载';
    });
    final watch = Stopwatch()..start();
    try {
      final target = await apk();
      await target.parent.create(recursive: true);
      if (!mounted) return;
      final response = await request(url);
      if (response.statusCode != 200) throw const HttpException('无法下载');
      final file = await target.open(mode: FileMode.write);
      try {
        await for (final bytes in response.timeout(
          const Duration(seconds: 25),
        )) {
          if (!mounted || !loading) return;
          received += bytes.length;
          if (received > size) throw const FormatException();
          await file.writeFrom(bytes);
          if (mounted && watch.elapsedMilliseconds > 120) {
            setState(() {});
            watch.reset();
          }
        }
      } finally {
        await file.close();
      }
      if (mounted && loading) await verify(target);
    } catch (_) {
      message = loading ? '下载失败，请检查网络及存储空间' : '下载已取消';
    } finally {
      client?.close(force: true);
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> install({bool ask = true}) async {
    try {
      final allowed = await channel.invokeMethod<bool>('allowed');
      if (!mounted) return;
      if (allowed != true) {
        setState(() => message = '请允许栖页安装应用，授权后返回继续');
        if (ask) {
          permissions = true;
          await channel.invokeMethod('permission');
        }
        return;
      }
      await channel.invokeMethod('install');
    } on PlatformException catch (e) {
      if (mounted) setState(() => message = e.message ?? '无法打开系统安装器');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('应用更新')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(22),
        children: [
          const SizedBox(height: 16),
          Icon(
            Icons.menu_book_rounded,
            size: 72,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 24),
          Text(
            '栖页  ' + (tag.isEmpty ? currentVersion : tag),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 10),
          Text(
            '当前版本 ' +
                currentVersion +
                (size > 0
                    ? '  ·  ' + (size / 1048576).toStringAsFixed(1) + ' MB'
                    : ''),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 36),
          if (checking || loading)
            LinearProgressIndicator(value: loading ? received / size : null),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              message +
                  (loading
                      ? '  ' + (100 * received / size).floor().toString() + '%'
                      : ''),
              textAlign: TextAlign.center,
            ),
          ),
          if (notes.isNotEmpty) ...[
            const Text(
              '更新内容',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(notes),
          ],
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.verified_user_outlined),
            title: Text('栖页 GitHub Releases'),
            subtitle: Text('仅手动检查更新，安装需系统确认'),
          ),
          if (!checking)
            FilledButton(
              onPressed: loading
                  ? () {
                      loading = false;
                      client?.close(force: true);
                    }
                  : ready
                  ? () => install()
                  : url.isEmpty
                  ? check
                  : download,
              child: Text(
                loading
                    ? '取消下载'
                    : ready
                    ? '继续安装'
                    : url.isEmpty
                    ? '重新检查'
                    : '下载更新',
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('稍后再说'),
          ),
        ],
      ),
    ),
  );
}
