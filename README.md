# 栖页 · Android 阅读器预览

[开发计划与进度](ROADMAP.md) · [Android 构建](https://github.com/JingleCate/reader/actions/workflows/android.yml)

本地阅读器，使用 Flutter 开发。当前仅构建 Android ARM64。

- 从系统文件选择器批量导入，内容去重，本机书架搜索、最近阅读。
- UTF-8 TXT 自动分章、目录和字号调整。超长章节按字节分段。
- EPUB 按书籍顺序提取文字，暂不还原图片与原版样式。
- PDF 支持缩放和页码恢复。文字书以章节及节内滚动比例续读，改变排版后位置可能有偏差。
- 跨设备同步已搁置。validation 中的回环测试仅供开发验证。

## 预览构建

在 Actions → Android ARM64 中手动运行，或更新主分支的 Android 工作流。成功后下载 reader-android-arm64，保留 7 天。APK 使用 Flutter 模板临时测试签名，不保证跨构建覆盖安装。卸载会清除应用内副本和进度，请保留原书。

源码位于 app。当前流水线用 Flutter 临时生成 Android 工程，固定工程与正式改名将在 P1 验证，详见 .github/workflows/android.yml。进度合并单测可单独运行 dart app/test/progress.dart。
