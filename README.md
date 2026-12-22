# 栖页 · Android 阅读器预览

[开发计划与进度](ROADMAP.md) · [Android 构建](https://github.com/JingleCate/reader/actions/workflows/android.yml)

本地阅读器，使用 Flutter 开发。当前仅构建 Android ARM64。

- 从系统文件选择器批量导入，内容去重，本机书架搜索、最近阅读。
- UTF-8 TXT 自动分章、目录和字号调整。超长章节按字节分段。
- EPUB 按书籍顺序提取文字，暂不还原图片与原版样式。
- PDF 支持缩放和页码恢复。文字书以章节及节内滚动比例续读，改变排版后位置可能有偏差。
- 跨设备同步已搁置。validation 中的回环测试仅供开发验证。

## 预览构建

在 Actions → Android ARM64 中手动运行，或更新主分支的 Android 工作流。成功后下载 qiye-android-arm64，保留 7 天。未配置栖页签名时使用临时测试签名，不保证跨构建覆盖安装。卸载会清除应用内副本和进度，请保留原书。

源码位于 app。固定 Android 工程在 app/android，使用 Flutter 3.50.4、JDK 17 和 Gradle 缓存，详见 .github/workflows/android.yml。进度合并单测可单独运行 dart app/test/progress.dart。

## 本地书库升级

0.1.1 首次启动会在事务中将应用目录内的旧 catalog.json 迁移到 SQLite，保留书籍文件、次序、设备标识及阅读位置。原 JSON 保留为升级时的快照，后续进度只写入数据库。迁移依赖应用数据仍在，无法恢复已卸载应用的数据。

## 签名配置

长期签名使用四项 Actions Secrets（QIYE_KEYSTORE_BASE64、QIYE_STORE_PASSWORD、QIYE_KEY_ALIAS、QIYE_KEY_PASSWORD）和证书 SHA-256 指纹变量 QIYE_CERT_SHA256（连续十六进制，无冒号）。配置不全或指纹不符时停止打包。全部为空时只生成临时签名预览。产物包含 APK、校验和及公开证书信息。
