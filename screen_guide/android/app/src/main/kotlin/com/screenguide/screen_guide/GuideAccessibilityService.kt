package com.screenguide.screen_guide

import android.accessibilityservice.AccessibilityButtonController
import android.accessibilityservice.AccessibilityService
import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Build
import android.provider.MediaStore
import android.util.Log
import android.view.Display
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import com.screenguide.screen_guide.logic.Box
import com.screenguide.screen_guide.logic.NodeView
import com.screenguide.screen_guide.logic.TreeCapture
import com.screenguide.screen_guide.logic.collectNodes
import com.screenguide.screen_guide.logic.contentKey
import com.screenguide.screen_guide.logic.treeFileName
import java.io.ByteArrayOutputStream
import java.io.File

// A. 수집: 접근성 버튼(■)을 누른 순간, 보고 있던 다른 앱 화면의 UI 트리와 스크린샷을 함께 찍는다.
//
// 흐름: ■ → 트리 + 스크린샷 → 스크린샷은 갤러리(Pictures/화면길잡이)에, 트리는 앱 캐시에 사진 지문 이름으로 저장
//       → 화면길잡이를 열어 기존 "갤러리에서 선택" 화면으로 보낸다. 분석은 사용자가 사진을 고른 뒤 기존 길로.
//       분석기는 고른 사진의 지문으로 트리를 찾아 붙인다 (Analyzer). 흐름·계약은 바뀌지 않는다.
//
// 지키는 것
// - 버튼을 눌렀을 때만 읽는다. 화면 바뀜 이벤트는 화면 클래스 이름 하나만 기억하고 글자는 읽지 않는다.
// - 화면길잡이 자기 화면은 읽지 않는다.
// - 트리는 앱 캐시(cache/captures)에만 두고 최근 MAX_KEPT개만 남긴다.
// - 로그에는 노드 수와 패키지 이름만. 글자·좌표는 찍지 않는다 (K10).
class GuideAccessibilityService : AccessibilityService() {
    private val tag = "ScreenGuide"
    private var lastActivity: String? = null
    private var lastActivityPackage: String? = null
    private var buttonCallback: AccessibilityButtonController.AccessibilityButtonCallback? = null

    companion object {
        private const val MAX_KEPT = 20
        const val EXTRA_OPEN_GALLERY = "screen_guide.open_gallery"
        private const val GALLERY_DIR = "Pictures/화면길잡이"
        @Volatile var running = false
            private set

        fun captureDir(cacheDir: File) = File(cacheDir, "captures")
    }

    override fun onServiceConnected() {
        running = true
        val cb = object : AccessibilityButtonController.AccessibilityButtonCallback() {
            override fun onClicked(controller: AccessibilityButtonController) = capture()
        }
        accessibilityButtonController.registerAccessibilityButtonCallback(cb)
        buttonCallback = cb
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event?.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        val pkg = event.packageName?.toString() ?: return
        if (pkg == packageName) return
        lastActivityPackage = pkg
        lastActivity = event.className?.toString()
    }

    override fun onInterrupt() {}

    override fun onUnbind(intent: Intent?): Boolean {
        running = false
        buttonCallback?.let { accessibilityButtonController.unregisterAccessibilityButtonCallback(it) }
        return super.onUnbind(intent)
    }

    /** 지금 보고 있는 화면 한 장: 트리를 먼저 읽고(화면이 바뀌기 전에), 같은 순간 스크린샷을 찍는다. */
    private fun capture() {
        val root = rootInActiveWindow ?: return
        val pkg = root.packageName?.toString() ?: return
        if (pkg == packageName) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) { Log.i(tag, "capture needs Android 11+"); return }

        val title = try { windows.firstOrNull { it.isActive }?.title?.toString() } catch (e: Exception) { null }
        val activity = if (lastActivityPackage == pkg) lastActivity else null
        val tree = TreeCapture(pkg, activity, title, collectNodes(InfoView(root)))

        takeScreenshot(Display.DEFAULT_DISPLAY, mainExecutor, object : TakeScreenshotCallback {
            override fun onSuccess(result: ScreenshotResult) {
                val png = try {
                    result.hardwareBuffer.use { hb ->
                        Bitmap.wrapHardwareBuffer(hb, result.colorSpace)?.copy(Bitmap.Config.ARGB_8888, false)?.let { b ->
                            ByteArrayOutputStream().also { b.compress(Bitmap.CompressFormat.PNG, 100, it); b.recycle() }.toByteArray()
                        }
                    }
                } catch (e: Exception) { null }
                if (png == null) { Log.i(tag, "capture screenshot failed"); return }
                save(tree, png)
            }
            override fun onFailure(errorCode: Int) { Log.i(tag, "capture screenshot failed $errorCode") }
        })
    }

    private fun save(tree: TreeCapture, png: ByteArray) {
        val key = contentKey(png)
        val dir = captureDir(cacheDir).apply { mkdirs() }
        prune(dir)
        TreeJson.write(tree, File(dir, treeFileName(key)))
        val saved = saveToGallery(png)
        Log.i(tag, "capture ${tree.packageName} nodes=${tree.nodes.size} gallery=$saved")
        if (saved) openGallery()
    }

    /** 스크린샷을 갤러리에 그대로(바이트 그대로) 저장한다. 앱이 만든 사진이라 갤러리 권한 범위와 상관없이 앱에서 보인다. */
    private fun saveToGallery(png: ByteArray): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "화면길잡이_${System.currentTimeMillis()}.png")
            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            put(MediaStore.Images.Media.RELATIVE_PATH, GALLERY_DIR)
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        return try {
            val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: return false
            contentResolver.openOutputStream(uri)?.use { it.write(png) } ?: return false
            values.clear(); values.put(MediaStore.Images.Media.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
            true
        } catch (e: Exception) { false }
    }

    /** 화면길잡이를 열어 기존 "갤러리에서 선택" 화면으로 보낸다 (MainActivity → Flutter의 CaptureLink). */
    private fun openGallery() {
        startActivity(Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(EXTRA_OPEN_GALLERY, true))
    }

    /** 오래된 트리부터 지워 최근 MAX_KEPT - 1개만 남긴다 (이번 것을 더하면 MAX_KEPT). */
    private fun prune(dir: File) {
        dir.listFiles().orEmpty().sortedByDescending { it.lastModified() }.drop(MAX_KEPT - 1).forEach { it.delete() }
    }

    /** AccessibilityNodeInfo를 순수 로직의 NodeView로 감싼다. */
    private class InfoView(private val n: AccessibilityNodeInfo) : NodeView {
        override val text get() = n.text?.toString()
        override val desc get() = n.contentDescription?.toString()
        override val viewId get() = n.viewIdResourceName
        override val className get() = n.className?.toString()
        override val box: Box get() = Rect().also { n.getBoundsInScreen(it) }.let { Box(it.left, it.top, it.right, it.bottom) }
        override val clickable get() = n.isClickable
        override val visible get() = n.isVisibleToUser
        override val childCount get() = n.childCount
        override fun child(i: Int): NodeView? = n.getChild(i)?.let { InfoView(it) }
    }
}
