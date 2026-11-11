package com.screenguide.screen_guide

import androidx.test.platform.app.InstrumentationRegistry
import com.screenguide.screen_guide.logic.GuidanceMap
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

// 계측 시험 공용: 시험 APK의 에셋 이미지를 앱 임시 폴더로 복사하고, 앱과 같은 Analyzer로 분석한다.
// 채널(MainActivity)만 빼고 Kotlin 쪽 경로는 앱과 같다: 파일 경로 → OCR → 규칙 → 개인정보 → ChannelCodec.encode.
object DeviceRun {
    private val target get() = InstrumentationRegistry.getInstrumentation().targetContext
    private val testAssets get() = InstrumentationRegistry.getInstrumentation().context.assets

    // Analyzer 하나를 같이 쓴다 (앱도 MainActivity에서 하나만 만든다)
    val analyzer: Analyzer by lazy { Analyzer(target) }

    /** 시험 APK 에셋(asset)을 앱 임시 폴더에 복사하고 그 경로를 돌려준다. 앱이 받는 imagePath와 같은 종류의 경로다. */
    fun copyAsset(asset: String): String {
        val out = File(target.cacheDir, "androidTest/" + asset.replace('/', '_'))
        out.parentFile!!.mkdirs()
        testAssets.open(asset).use { i -> out.outputStream().use { i.copyTo(it) } }
        return out.absolutePath
    }

    fun assetList(dir: String): List<String> =
        (testAssets.list(dir) ?: emptyArray()).sorted().map { "$dir/$it" }

    /** 분석 한 번. 채널이 받을 응답 Map을 그대로 돌려준다. */
    fun analyze(path: String, screens: List<GuidanceMap> = emptyList(), selector: String? = null,
                timeoutSec: Long = 30): Map<String, Any?> {
        val latch = CountDownLatch(1)
        var out: Map<String, Any?>? = null
        analyzer.analyze(AnalyzeRequest("device-test", path, screens, selector)) { out = it; latch.countDown() }
        check(latch.await(timeoutSec, TimeUnit.SECONDS)) { "분석 응답이 ${timeoutSec}초 안에 오지 않음" }
        return out!!
    }

    /** 결과 파일은 앱 files 폴더에 쓴다. 꺼낼 때: adb shell run-as com.screenguide.screen_guide cat files/<name> */
    fun writeResult(name: String, text: String) = File(target.filesDir, name).writeText(text)
    fun appendResult(name: String, line: String) = File(target.filesDir, name).appendText(line + "\n")

    @Suppress("UNCHECKED_CAST")
    fun Map<String, Any?>.sub(key: String) = this[key] as Map<String, Any?>
}
