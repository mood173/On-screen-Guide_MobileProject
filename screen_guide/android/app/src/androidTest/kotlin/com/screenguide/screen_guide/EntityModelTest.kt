package com.screenguide.screen_guide

import android.os.SystemClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.entityextraction.EntityExtractionRemoteModel
import com.google.mlkit.nl.entityextraction.EntityExtractorOptions
import com.screenguide.screen_guide.DeviceRun.sub
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeFalse
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.util.concurrent.TimeUnit

// N1: 개체 추출 모델이 없을 때 기다리지 않고 mlkit: failed 로 응답하는지, 내려받은 뒤 다음 분석부터 ok 인지.
// 앱 데이터를 지운 뒤(adb shell pm clear) 실행해야 "모델 없음"부터 볼 수 있다. 결과는 files/entity_model.txt.
@RunWith(AndroidJUnit4::class)
class EntityModelTest {
    private val model = EntityExtractionRemoteModel.Builder(EntityExtractorOptions.KOREAN).build()
    private fun downloaded() = Tasks.await(RemoteModelManager.getInstance().isModelDownloaded(model), 10, TimeUnit.SECONDS)
    private fun note(s: String) = DeviceRun.appendResult("entity_model.txt", s)

    private fun run(path: String): Map<String, Any?> {
        val r = DeviceRun.analyze(path)
        val t = r.sub("timingMs")
        note("mlkit=${r.sub("piiEngine")["mlkit"]} ocr=${t["ocr"]}ms total=${t["total"]}ms " +
             "pii=${(r["pii"] as List<*>).map { (it as Map<*, *>)["type"] }}")
        return r
    }

    @Test fun 모델이_없으면_기다리지_않고_failed() {
        assumeFalse("모델이 이미 있다 (pm clear 뒤 실행할 것)", downloaded())
        note("== 모델 없음 상태에서 분석")
        val r = run(DeviceRun.copyAsset("sample_chat.png"))
        assertEquals("failed", r.sub("piiEngine")["mlkit"])
        val t = r.sub("timingMs")
        // OCR 뒤 개체 추출 단계에서 쓴 시간: 모델 확인만 하고 넘어가야 한다 (1500ms 대기 없음)
        val after = (t["total"] as Number).toLong() - (t["ocr"] as Number).toLong()
        note("OCR 뒤 시간 ${after}ms")
        assertTrue("OCR 뒤 ${after}ms", after < 500)
    }

    @Test fun 내려받은_뒤에는_ok() {
        val path = DeviceRun.copyAsset("sample_chat.png")
        if (!downloaded()) {
            note("== 모델 없음: 분석 한 번으로 내려받기 시작")
            run(path)
            val t0 = SystemClock.elapsedRealtime()
            while (!downloaded() && SystemClock.elapsedRealtime() - t0 < 180_000) Thread.sleep(2_000)
            note("내려받기 대기 ${SystemClock.elapsedRealtime() - t0}ms, 결과 downloaded=${downloaded()}")
        }
        assumeTrue("180초 안에 모델을 내려받지 못함 (네트워크 확인)", downloaded())
        note("== 모델 있음 상태에서 분석 3회")
        repeat(3) {
            val r = run(path)
            assertEquals("ok", r.sub("piiEngine")["mlkit"])
        }
    }
}
