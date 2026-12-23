# 栖页 · Android 阅读器预览

[开发计划与进度](ROADMAP.md) · [Android 构建](https://github.com/JingleCate/reader/actions/workflows/android.yml)

本地阅读器，使用 Flutter 开发。当前仅构建 Android ARM64。

- 从文件选择器批量导入或扫描选定目录及子目录。网格和列表可切换，支持搜索、排序、编辑书籍信息和封面。长按多选，移出书架可恢复。删除副本只清理应用内部复制的文件，重新导入相同内容可找回进度。
- TXT 支持 UTF-8、GBK、GB18030、UTF-16 大小端。自动检测有误时从右上角「文本解析」纠正编码或设置分章正则。首次阅读会在内部存储生成 UTF-8 副本及索引，需要额外空间。
- 按正文偏移定位，支持章节预读及全文字面搜索，每次显示前 200 处匹配。旧版节内比例定位升级时可能有偏差。
- TXT 点中间显示工具栏。阅读设置提供滚动、覆盖、平移和无动画翻页，支持字体导入、字距、行距、边距、纸色、亮度、点击区域及音量键翻页。
- EPUB 默认重排，右上角文档按钮切换原书样式。读取本地图片、封面和多级目录，点脚注后用返回键回原文。按段落和段内偏移续读。禁用书内脚本、外链和网络资源，复杂固定版式可能有差异。
- PDF 支持连续和单页，点网格查看缩略图或内嵌目录。双指缩放，使用「本页裁边」按内容适宽，点「整页」或「适宽」复原。保存页码、视口中心和缩放。裁边只改变当前视图。
- 暂停跨设备同步。

## 预览构建

在 Actions → Android ARM64 中手动运行，或更新主分支的 Android 工作流。成功后下载 qiye-android-arm64，保留 7 天。仅接受栖页长期签名，缺少密钥或证书不匹配均终止。旧临时签名测试包需先卸载。卸载会清除应用内副本和进度，请保留原书。

源码位于 app。固定 Android 工程在 app/android，使用 Flutter 3.50.4、JDK 21 和 Gradle 缓存，详见 .github/workflows/android.yml。进度合并单测可单独运行 dart app/test/progress.dart。

## 本地书库升级

0.1.1 首次启动会在事务中将应用目录内的旧 catalog.json 迁移到 SQLite，保留书籍文件、次序、设备标识及阅读位置。原 JSON 保留为升级时的快照，后续进度只写入数据库。迁移依赖应用数据仍在，无法恢复已卸载应用的数据。

## 签名配置

长期签名使用四项 Actions Secrets（QIYE_KEYSTORE_BASE64、QIYE_STORE_PASSWORD、QIYE_KEY_ALIAS、QIYE_KEY_PASSWORD）和证书 SHA-256 指纹变量 QIYE_CERT_SHA256（连续十六进制，无冒号）。配置不全或指纹不符时停止打包。全部为空时也会停止。产物包含 APK、校验和及公开证书信息。

在 main 上手动运行 Android ARM64，选择 verify 仅检查密钥和证书，preview 生成 7 天预览，beta 创建预发布，stable 创建正式 Release。自动触发只生成预览。正式版和预览版共用栖页签名。应用只主动检查更高版本的正式 Release。
