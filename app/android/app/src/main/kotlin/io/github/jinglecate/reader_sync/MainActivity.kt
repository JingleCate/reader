package io.github.jinglecate.reader_sync

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract as Docs
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import java.util.zip.ZipFile

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private var picker: MethodChannel.Result? = null

    private fun background(result: MethodChannel.Result, block: () -> Any?) {
        worker.execute {
            try {
                val data = block()
                runOnUiThread { result.success(data) }
            } catch (e: Exception) {
                runOnUiThread { result.error("read", e.message, null) }
            }
        }
    }
    private fun encodings(head:ByteArray, requested:String):List<String> {
        fun b(i:Int) = head.getOrNull(i)?.toInt()?.and(255) ?: -1
        val pairs=head.size/2
        val even=(0 until pairs).count { b(2*it)==0 }
        val odd=(0 until pairs).count { b(2*it+1)==0 }
        fun lines(little:Boolean)=(0 until pairs).count {
            if(little)b(2*it)==10 && b(2*it+1)==0 else b(2*it)==0 && b(2*it+1)==10
        }
        return when {
            requested!="自动" -> listOf(requested)
            b(0)==255 && b(1)==254 -> listOf("UTF-16LE")
            b(0)==254 && b(1)==255 -> listOf("UTF-16BE")
            b(0)==239 && b(1)==187 && b(2)==191 -> listOf("UTF-8")
            pairs>2 && (odd>pairs/3 || lines(true)>lines(false) && lines(true)>0) -> listOf("UTF-16LE","UTF-8","GB18030")
            pairs>2 && (even>pairs/3 || lines(false)>lines(true) && lines(false)>0) -> listOf("UTF-16BE","UTF-8","GB18030")
            else -> listOf("UTF-8","GB18030")
        }
    }

    private fun previewText(bytes:ByteArray):String {
        for (name in encodings(bytes,"自动")) {
            try {
                val chars=java.nio.CharBuffer.allocate(bytes.size)
                val status=java.nio.charset.Charset.forName(name).newDecoder()
                    .decode(java.nio.ByteBuffer.wrap(bytes),chars,false)
                if (!status.isError) {
                    chars.flip()
                    return chars.toString()
                }
            } catch (_: Exception) {}
        }
        return ""
    }

    private fun normalize(path:String, requested:String):String {
        val input=File(path)
        val output=File(path+".utf8")
        val tmp=File(path+".utf8.part")
        val head=input.inputStream().use { stream ->
            val bytes=ByteArray(8192)
            bytes.copyOf(stream.read(bytes).coerceAtLeast(0))
        }
        val guesses=encodings(head,requested)
        try {
            for(name in guesses){
                try{
                    val decoder=java.nio.charset.Charset.forName(name).newDecoder()
                    java.io.InputStreamReader(input.inputStream(),decoder).buffered().use { reader ->
                        tmp.bufferedWriter(Charsets.UTF_8).use { writer ->
                            val buf=CharArray(32768)
                            var first=true
                            var cr=false
                            while(true){
                                val n=reader.read(buf)
                                if(n<0)break
                                val out=StringBuilder(n)
                                for(i in 0 until n){
                                    val c=buf[i]
                                    if(first){first=false;if(c=='\uFEFF')continue}
                                    if(c=='\n' && cr){cr=false;continue}
                                    cr=c=='\r'
                                    out.append(if(cr)'\n' else c)
                                }
                                writer.append(out)
                            }
                        }
                    }
                    require(tmp.length()>0 && tmp.renameTo(output))
                    return name
                }catch(e:java.nio.charset.CharacterCodingException){continue}
            }
            error("编码不匹配")
        }finally{tmp.delete()}
    }

private var keys = false
    private var controls: MethodChannel? = null
    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean {
        if(keys && (event.keyCode==24 || event.keyCode==25)){
            if(event.action==android.view.KeyEvent.ACTION_DOWN && event.repeatCount==0)
                controls?.invokeMethod("page",if(event.keyCode==25)1 else -1)
            return true
        }
        return super.dispatchKeyEvent(event)
    }
    private var documentResult: MethodChannel.Result? = null
    private var documentFile: File? = null
    private var voice: android.speech.tts.TextToSpeech? = null
    private var speaking: MethodChannel.Result? = null
    private var utterance = 0
    private var initialized = false
    private val ui = android.os.Handler(android.os.Looper.getMainLooper())

    private fun finishSpeech(id: String?, ok: Boolean) {
        if (id != utterance.toString()) return
        val pending = speaking
        speaking = null
        pending?.success(ok)
    }

    private fun stopSpeech(){
        voice?.stop()
        finishSpeech(utterance.toString(), false)
    }

    private fun say(text:String, rate:Float, result:MethodChannel.Result) {
        stopSpeech()
        val id = (++utterance).toString()
        speaking = result
        fun speakNow() {
            val engine = voice ?: return finishSpeech(id,false)
            if (id != utterance.toString() || speaking == null) return
            try {
                val offline = engine.voices.orEmpty().filter { !it.isNetworkConnectionRequired && !it.features.orEmpty().contains("notInstalled") }
                val local = offline.firstOrNull { it.locale.language == "zh" }
                    ?: offline.firstOrNull { it.locale.language == java.util.Locale.getDefault().language }
                if (local == null || engine.setVoice(local) < 0) {
                    finishSpeech(id,false)
                    return
                }
                engine.setSpeechRate(rate)
                engine.setOnUtteranceProgressListener(object : android.speech.tts.UtteranceProgressListener() {
                    override fun onStart(key:String?) {}
                    override fun onDone(key:String?) { ui.post { finishSpeech(key,true) } }
                    @Deprecated("Android TTS callback")
                    override fun onError(key:String?) { ui.post { finishSpeech(key,false) } }
                })
                if (engine.speak(text,android.speech.tts.TextToSpeech.QUEUE_FLUSH,null,id)<0) finishSpeech(id,false)
            } catch (_:Exception) { finishSpeech(id,false) }
        }
        if (initialized) { speakNow(); return }
        voice?.shutdown()
        voice = android.speech.tts.TextToSpeech(applicationContext) { status ->
            ui.post {
                if (id == utterance.toString()) {
                    initialized = status == android.speech.tts.TextToSpeech.SUCCESS
                    if (initialized) speakNow() else finishSpeech(id,false)
                }
            }
        }
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
val apk = File(cacheDir, "updates/qiye.apk")
        MethodChannel(engine.dartExecutor.binaryMessenger, "qiye/local").setMethodCallHandler { call,result ->
            when(call.method) {
                "speak" -> say(call.argument<String>("text")!!,call.argument<Double>("rate")!!.toFloat(),result)
                "stop" -> {stopSpeech();result.success(null)}
                "export","import" -> {
                    if(documentResult!=null) {result.error("busy","文件选择中",null);return@setMethodCallHandler}
                    val exporting=call.method=="export"
                    val intent=Intent(if(exporting)Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                    intent.type=if(exporting)"application/octet-stream" else "*/*"
                    if(exporting)intent.putExtra(Intent.EXTRA_TITLE,"栖页-"+System.currentTimeMillis()+".qiye")
                    documentFile=File(call.arguments as String)
                    documentResult=result
                    try{startActivityForResult(intent,if(exporting)730 else 731)}
                    catch(e:Exception){documentResult=null;documentFile=null;result.error("picker",e.message,null)}
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "qiye/update").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "allowed" -> result.success(android.os.Build.VERSION.SDK_INT < 26 || packageManager.canRequestPackageInstalls())
                    "permission" -> {
                        startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + packageName)))
                        result.success(null)
                    }
                    "verify", "install" -> {
                        @Suppress("DEPRECATION")
                        val flags = if (android.os.Build.VERSION.SDK_INT >= 28)
                            android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES else android.content.pm.PackageManager.GET_SIGNATURES
                        val next = packageManager.getPackageArchiveInfo(apk.path, flags) ?: error("安装包无法读取")
                        val current = packageManager.getPackageInfo(packageName, flags)
                        check(next.packageName == packageName) { "安装包与当前应用不符" }
                        @Suppress("DEPRECATION")
                        fun code(p: android.content.pm.PackageInfo) = if (android.os.Build.VERSION.SDK_INT >= 28) p.longVersionCode else p.versionCode.toLong()
                        @Suppress("DEPRECATION")
                        fun signatures(p: android.content.pm.PackageInfo) = if (android.os.Build.VERSION.SDK_INT >= 28)
                            p.signingInfo?.apkContentsSigners?.toSet() else p.signatures?.toSet()
                        val certs = signatures(current)
                        check(!certs.isNullOrEmpty() && certs == signatures(next)) { "签名不同，无法覆盖安装。请保留当前应用与数据。" }
                        check(code(next) > code(current)) { "安装包版本不高于当前版本" }
                        if (call.method == "install") {
                            val uri = androidx.core.content.FileProvider.getUriForFile(this, packageName + ".updates", apk)
                            startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("update", e.message, null)
            }
        }

        controls=MethodChannel(engine.dartExecutor.binaryMessenger,"qiye/controls")
        controls?.setMethodCallHandler { call, result ->
            keys=call.argument<Boolean>("volume") ?: false
            val attrs=window.attributes
            attrs.screenBrightness=(call.argument<Double>("light") ?: -1.0).toFloat()
            window.attributes=attrs
            result.success(null)
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "qiye/files").setMethodCallHandler { call, result ->
            when(call.method) {
                "normalize" -> background(result) {
                    normalize(call.argument<String>("path")!!,call.argument<String>("encoding")!!)
                }
                "documents", "folder" -> {
                    if (picker != null) result.error("busy", null, null)
                    else {
                        val tree = call.method == "folder"
                        val intent = if (tree) Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                        else Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                        }
                        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                        picker = result
                        try {
                            startActivityForResult(intent, if (tree) 721 else 722)
                        } catch (e: Exception) {
                            picker = null
                            result.error("picker", "无法打开文件选择器", null)
                        }
                    }
                }
                "opening" -> background(result) {
                    File(call.arguments as String).inputStream().use { input ->
                        val bytes=ByteArray(8192)
                        previewText(bytes.copyOf(input.read(bytes).coerceAtLeast(0)))
                    }
                }
                "inspectDocument" -> background(result) {
                    val uri = Uri.parse(call.argument<String>("uri")!!)
                    val grant = Uri.parse(call.argument<String>("grant")!!)
                    val reference = call.argument<Boolean>("reference") == true
                    val target = call.argument<String>("target")?.let { File(it) }
                    val head = java.io.ByteArrayOutputStream(8192)
                    val digest = java.security.MessageDigest.getInstance("SHA-256")
                    var length = 0L
                    require(uri.scheme == "content")
                    requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                        target?.outputStream().use { output ->
                            val buffer = ByteArray(65536)
                            while (true) {
                                val n = input.read(buffer)
                                if (n < 0) break
                                if (head.size() < 8192) head.write(buffer,0,minOf(n,8192-head.size()))
                                digest.update(buffer, 0, n)
                                output?.write(buffer, 0, n)
                                length += n
                            }
                        }
                    }
                    if (length == 0L) error("空文件")
                    if (reference) {
                        try {
                            contentResolver.takePersistableUriPermission(grant, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        } catch (e: SecurityException) {
                            error("无法长期授权，请使用复制导入")
                        }
                    }
                    mapOf("opening" to (if (call.argument<Boolean>("text")==true) previewText(head.toByteArray()) else ""), "size" to length, "id" to java.math.BigInteger(1, digest.digest()).toString(16).padStart(64, '0'))
                }
                "releaseDocument" -> background(result) {
                    contentResolver.releasePersistableUriPermission(Uri.parse(call.arguments as String), Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    true
                }
                "cover" -> background(result) {
                    val path = call.arguments as String
                    val file = File(path)
                    val out = File(path+".cover")
                    if(path.endsWith(".pdf")){
                        ParcelFileDescriptor.open(file,ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                            PdfRenderer(fd).use { pdf ->
                                pdf.openPage(0).use { page ->
                                    val bitmap=Bitmap.createBitmap(360,(360.0*page.height/page.width).toInt().coerceIn(96,800),Bitmap.Config.ARGB_8888)
                                    bitmap.eraseColor(-1)
                                    page.render(bitmap,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                    out.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG,88,it) }
                                    bitmap.recycle()
                                }
                            }
                        }
                    } else {
                        ZipFile(file).use { zip ->
                            val images=zip.entries().asSequence().filter { it.size in 1L..8388608L && it.name.lowercase().matches(Regex(".*[.](png|jpg|jpeg|webp)")) }.toList()
                            val entry=images.firstOrNull { it.name.contains("cover",true) } ?: images.firstOrNull() ?: return@background null
                            zip.getInputStream(entry).use { input -> out.outputStream().use { input.copyTo(it) } }
                        }
                    }
                    out.path
                }
                else -> result.notImplemented()
            }
        }
    }
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?) {
        if(requestCode==730 || requestCode==731){
            val result=documentResult ?: return
            documentResult=null
            val file=documentFile!!
            documentFile=null
            val uri=data?.data
            if(resultCode!=Activity.RESULT_OK || uri==null){result.success(false);return}
            background(result) {
                if(requestCode==730){
                    requireNotNull(contentResolver.openOutputStream(uri,"wt")).use { out -> file.inputStream().use { it.copyTo(out) } }
                } else {
                    requireNotNull(contentResolver.openInputStream(uri)).use { input -> file.outputStream().use { input.copyTo(it) } }
                }
                true
            }
            return
        }
        if (requestCode != 721 && requestCode != 722) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = picker ?: return
        picker = null
        if (resultCode != Activity.RESULT_OK || data == null) { result.success(null); return }
        background(result) {
            val rows = mutableListOf<Map<String, String>>()
            if (requestCode == 722) {
                val selected = linkedSetOf<Uri>()
                data.clipData?.let { list ->
                    for (i in 0 until list.itemCount) list.getItemAt(i).uri?.let { selected.add(it) }
                }
                data.data?.let { selected.add(it) }
                for (uri in selected) {
                    val name = runCatching {
                        contentResolver.query(uri, arrayOf(Docs.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use {
                            if (it.moveToFirst()) it.getString(0) else null
                        }
                    }.getOrNull() ?: uri.lastPathSegment?.substringAfterLast('/') ?: "未知文件"
                    rows.add(mapOf("uri" to uri.toString(), "grant" to uri.toString(), "name" to name))
                }
            } else {
                val root = requireNotNull(data.data)
                val seen = mutableSetOf<String>()
                val queue = java.util.ArrayDeque<Pair<String,String>>()
                queue.add(Docs.getTreeDocumentId(root) to "所选目录")
                val fields = arrayOf(Docs.Document.COLUMN_DOCUMENT_ID, Docs.Document.COLUMN_DISPLAY_NAME, Docs.Document.COLUMN_MIME_TYPE)
                while (queue.isNotEmpty()) {
                    val (id, label) = queue.removeFirst()
                    if (!seen.add(id)) continue
                    try {
                        val children = Docs.buildChildDocumentsUriUsingTree(root, id)
                        requireNotNull(contentResolver.query(children, fields, null, null, null)).use { cursor ->
                            while (cursor.moveToNext()) {
                                val child = cursor.getString(0) ?: continue
                                val name = cursor.getString(1) ?: continue
                                if (cursor.getString(2) == Docs.Document.MIME_TYPE_DIR) queue.add(child to name)
                                else if (name.substringAfterLast('.').lowercase() in listOf("txt","epub","pdf")) {
                                    val uri = Docs.buildDocumentUriUsingTree(root, child)
                                    rows.add(mapOf("uri" to uri.toString(), "grant" to root.toString(), "name" to name))
                                }
                            }
                        }
                    } catch (e: Exception) {
                        rows.add(mapOf("name" to label, "error" to "无法扫描子目录"))
                    }
                }
            }
            rows
        }
    }
    override fun onDestroy(){stopSpeech();voice?.shutdown();voice=null;worker.shutdown();super.onDestroy()}
}
