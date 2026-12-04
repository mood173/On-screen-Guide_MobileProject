package com.screenguide.screen_guide

import com.screenguide.screen_guide.logic.TreeSignature
import org.junit.Assert.assertFalse
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

// 트리 경로용 선택 칸(treePath, target.viewId/desc, screens[].tree)을 계약이 어떻게 읽는지.
// 기존 v1 요청은 ChannelCodecTest가 예시 파일로 확인한다 — 여기서는 칸이 없을 때 기존과 같은지도 본다.
class ChannelCodecTreeTest {
    private fun req(extra: Map<String, Any?> = emptyMap(), screen: Map<String, Any?> = emptyMap(), target: Any? = null) =
        mapOf(
            "requestId" to "r1",
            "imagePath" to "/x.png",
            "guidance" to mapOf("packageName" to "", "screens" to listOf(
                mapOf("screenId" to "settings.home", "anchors" to listOf("가", "나")) + screen)),
        ) + (if (target != null) mapOf("target" to target) else emptyMap()) + extra

    @Test fun c01_선택칸이_없으면_기존과_같다() {
        val r = ChannelCodec.decode(req(target = mapOf("selector" to "알림")))!!
        assertEquals("알림", r.selector)
        assertNull(r.treePath); assertNull(r.targetViewId); assertNull(r.targetDesc)
        assertEquals(TreeSignature(), r.screens.single().tree)
    }

    @Test fun c02_트리_칸을_읽는다() {
        val r = ChannelCodec.decode(req(
            extra = mapOf("treePath" to "/cache/captures/tree_1.json"),
            screen = mapOf("tree" to mapOf("titles" to listOf("설정"), "viewIds" to listOf("android:id/title"))),
            target = mapOf("selector" to "배터리", "viewId" to "android:id/title"),
        ))!!
        assertEquals("/cache/captures/tree_1.json", r.treePath)
        assertEquals("android:id/title", r.targetViewId)
        assertEquals(listOf("설정"), r.screens.single().tree.titles)
        assertEquals(emptyList<String>(), r.screens.single().tree.activities)
    }

    @Test fun c03_아이콘_버튼은_selector_없이_desc만() {
        val r = ChannelCodec.decode(req(target = mapOf("desc" to "뒤로 이동")))
        assertNotNull(r); assertNull(r!!.selector); assertEquals("뒤로 이동", r.targetDesc)
    }

    @Test fun c04_target이_비면_형식오류() = assertNull(ChannelCodec.decode(req(target = emptyMap<String, Any>())))

    @Test fun c05_타입이_틀리면_형식오류() {
        assertNull(ChannelCodec.decode(req(extra = mapOf("treePath" to 3))))
        assertNull(ChannelCodec.decode(req(screen = mapOf("tree" to "x"))))
        assertNull(ChannelCodec.decode(req(screen = mapOf("tree" to mapOf("titles" to listOf(1))))))
        assertNull(ChannelCodec.decode(req(target = mapOf("selector" to "알림", "viewId" to 5))))
    }

    @Test fun c06_빈_treePath는_없는_것으로() = assertNull(ChannelCodec.decode(req(extra = mapOf("treePath" to " ")))!!.treePath)

    // ---------- 12/02 ----------
    @Test fun c07_맵_조각의_앱_이름을_읽는다_빈_값은_null() {
        assertNull(ChannelCodec.decode(req())!!.packageName)
        val g = mapOf("packageName" to "com.android.settings", "screens" to emptyList<Any>())
        assertEquals("com.android.settings", ChannelCodec.decode(req(extra = mapOf("guidance" to g)))!!.packageName)
        assertNull(ChannelCodec.decode(req(extra = mapOf("guidance" to mapOf("packageName" to 1, "screens" to emptyList<Any>())))))
    }

    // ---------- 12/04: 화면마다 앱 ----------
    @Test fun c09_화면의_앱_이름을_읽는다_없거나_빈_값은_null() {
        assertNull(ChannelCodec.decode(req())!!.screens.single().packageName)
        assertNull(ChannelCodec.decode(req(screen = mapOf("packageName" to "")))!!.screens.single().packageName)
        assertEquals("com.nhn.android.nmap",
            ChannelCodec.decode(req(screen = mapOf("packageName" to "com.nhn.android.nmap")))!!.screens.single().packageName)
        assertNull(ChannelCodec.decode(req(screen = mapOf("packageName" to 3))))
    }

    private fun result(hint: String?) = AnalyzeResult("r1", 10, 20, null, emptyList(), null, emptyList(), true, false, 1, 2, hint)

    @Test fun c08_숨은_구역_안내는_있을_때만_응답에_넣는다() {
        assertFalse(ChannelCodec.encode(result(null)).containsKey("hint"))
        assertEquals("아래쪽에 있어요", ChannelCodec.encode(result("아래쪽에 있어요"))["hint"])
    }
}
