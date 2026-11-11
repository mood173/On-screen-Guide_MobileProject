package com.screenguide.screen_guide

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.screenguide.screen_guide.DeviceRun.sub
import com.screenguide.screen_guide.logic.GuidanceMap
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

// 기능 맵 내용 만들기 (분석AI_제작범위 2-1). 대상 앱 화면 캡처(docs/MinJun/map_capture/<앱>/*.png)를
// 앱과 같은 Kotlin 분석기(실제 ML Kit)로 돌린다. 결과는 앱 files 폴더에 JSON으로 쓴다.
//   adb shell run-as com.screenguide.screen_guide cat files/ocr_dump.json
//   adb shell run-as com.screenguide.screen_guide cat files/map_check.json
// 설정 앱 화면이라 개인정보가 없어서 인식 글자를 그대로 파일에 쓴다. 사용자 이미지에 쓰는 시험이 아니다.
@RunWith(AndroidJUnit4::class)
class CaptureOcrTest {
    private val app = InstrumentationRegistry.getArguments().getString("app") ?: "settings"
    private fun captures() = DeviceRun.assetList(app).filter { it.endsWith(".png") }

    /** 1) 캡처마다 인식된 줄 목록 (맵 없이). 앵커·선택자를 고르는 재료. */
    @Test fun ocr_dump() {
        val out = JSONArray()
        for (asset in captures()) {
            val r = DeviceRun.analyze(DeviceRun.copyAsset(asset))
            val size = r.sub("imageSize")
            out.put(JSONObject()
                .put("file", asset.substringAfterLast('/'))
                .put("w", size["w"]).put("h", size["h"])
                .put("ocrMs", r.sub("timingMs")["ocr"])
                .put("lines", JSONArray((r["elements"] as List<*>).map { e ->
                    val m = e as Map<*, *>
                    JSONObject().put("label", m["label"]).put("box", JSONArray(m["box"] as List<*>))
                })))
        }
        DeviceRun.writeResult("ocr_dump.json", out.toString(1))
    }

    /**
     * 2) 맵으로 식별·대상 찾기 확인. 입력: <앱>/map_check.json
     *    { "screens": [{screenId, anchors}], "captures": [{file, screenId, selectors: [..]}] }
     * 캡처마다: 선택자 없이 한 번(식별), 선택자마다 한 번(대상 찾기). 기대와 다른 것을 모아 한 번에 실패시킨다.
     */
    @Test fun map_check() {
        val spec = JSONObject(InstrumentationRegistry.getInstrumentation().context.assets
            .open("$app/map_check.json").bufferedReader().readText())
        val screens = spec.getJSONArray("screens").let { a -> (0 until a.length()).map { i ->
            val s = a.getJSONObject(i)
            GuidanceMap(s.getString("screenId"), s.getJSONArray("anchors").let { an -> (0 until an.length()).map { an.getString(it) } })
        } }
        val wrong = mutableListOf<String>()
        val out = JSONArray()
        val caps = spec.getJSONArray("captures")
        for (i in 0 until caps.length()) {
            val c = caps.getJSONObject(i)
            val file = c.getString("file")
            val want = if (c.isNull("screenId")) null else c.getString("screenId")
            val path = DeviceRun.copyAsset("$app/$file")
            val first = DeviceRun.analyze(path, screens)
            val row = JSONObject().put("file", file).put("want", want ?: JSONObject.NULL)
                .put("screenId", first["screenId"] ?: JSONObject.NULL)
                .put("totalMs", first.sub("timingMs")["total"])
            if (first["screenId"] != want) wrong += "$file: screenId ${first["screenId"]} (기대 $want)"
            val targets = JSONArray()
            val sels = c.optJSONArray("selectors") ?: JSONArray()
            for (j in 0 until sels.length()) {
                val sel = sels.getString(j)
                val r = DeviceRun.analyze(path, screens, sel)
                @Suppress("UNCHECKED_CAST") val t = r["target"] as Map<String, Any?>?
                targets.put(JSONObject().put("selector", sel)
                    .put("label", t?.get("label") ?: JSONObject.NULL)
                    .put("match", t?.get("match") ?: JSONObject.NULL)
                    .put("box", t?.let { JSONArray(it["box"] as List<*>) } ?: JSONObject.NULL))
                if (t == null) wrong += "$file: 선택자 '$sel' 대상 없음"
                else if (t["match"] != "exact") wrong += "$file: 선택자 '$sel' → '${t["label"]}' (${t["match"]})"
            }
            out.put(row.put("targets", targets))
        }
        DeviceRun.writeResult("map_check.json", out.toString(1))
        assertEquals("기대와 다른 것:\n" + wrong.joinToString("\n"), 0, wrong.size)
    }
}
