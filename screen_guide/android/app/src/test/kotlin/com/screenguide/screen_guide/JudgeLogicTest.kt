package com.screenguide.screen_guide

import com.screenguide.screen_guide.logic.*
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

// LLM 판단기의 순수 부분: 질문 만들기, 답 읽기, 규칙에 덧붙이는 안전장치. 모델 없이 가짜 판단기로 돈다.
class JudgeLogicTest {
    private fun el(label: String, top: Int) = UiElement(label, Box(0, top, 500, top + 40))
    private val elements = listOf(el("알림", 100), el("앱 알림", 200), el("개별 앱의 알림 제어", 240), el("플래시 알림", 300))
    private val maps = listOf(
        GuidanceMap("settings.home", listOf("블루투스, 페어링", "언어, 동작, 시간")),
        GuidanceMap("settings.notifications", listOf("알림 쿨다운", "플래시 알림")),
    )
    private fun fixed(answer: String?): LlmJudge = LlmJudge { answer }

    // ---------- 질문 ----------
    @Test fun q01_질문에_기호와_번호를_붙인다() {
        val p = judgePrompt(judgeInput(elements, maps, "앱 알림 켜기"))
        assertTrue(p.contains("A: settings.home"))
        assertTrue(p.contains("B: settings.notifications"))
        assertTrue(p.contains("2: 앱 알림"))
        assertTrue(p.contains("[찾을 버튼] 앱 알림 켜기"))
    }

    @Test fun q02_찾을_버튼이_없으면_줄은_묻지_않는다() {
        val p = judgePrompt(judgeInput(elements, maps, null))
        assertFalse(p.contains("[찾을 버튼]"))
    }

    @Test fun q03_줄수와_길이를_자른다() {
        val many = List(100) { el("가".repeat(100), it * 10) }
        val input = judgeInput(many, maps, null)
        assertEquals(JUDGE_MAX_LINES, input.lines.size)
        assertEquals(JUDGE_MAX_LINE_CHARS, input.lines[0].length)
    }

    // ---------- 답 읽기 ----------
    private val input = judgeInput(elements, maps, "앱 알림 켜기")

    @Test fun p01_정상_답() = assertEquals(JudgeAnswer("settings.notifications", 1), parseJudge("화면=B 줄=2", input))
    @Test fun p02_콜론과_소문자도_읽는다() = assertEquals(JudgeAnswer("settings.notifications", 1), parseJudge("화면: b, 줄: 2", input))
    @Test fun p03_모름() = assertEquals(JudgeAnswer.UNKNOWN, parseJudge("화면=모름 줄=모름", input))
    @Test fun p04_목록_밖의_기호와_번호는_모름() = assertEquals(JudgeAnswer.UNKNOWN, parseJudge("화면=Z 줄=99", input))
    @Test fun p05_형식이_틀리면_모름() = assertEquals(JudgeAnswer.UNKNOWN, parseJudge("알림 화면 같아요", input))
    @Test fun p06_빈_답() = assertEquals(JudgeAnswer.UNKNOWN, parseJudge(null, input))

    // ---------- 규칙에 덧붙이기 ----------
    @Test fun j01_판단기가_없으면_규칙_그대로() {
        val r = applyJudge(elements, maps, "앱 알림 켜기", null, null, judge = null)
        assertNull(r.screen); assertNull(r.target); assertFalse(r.usedJudge)
    }

    @Test fun j02_서명으로_확정되고_대상도_찾으면_부르지_않는다() {
        var called = 0
        val t = TargetMatch(elements[1], MatchKind.EXACT)
        val r = applyJudge(elements, maps, "앱 알림", maps[1], t, LlmJudge { called++; "화면=A 줄=1" },
            basis = ScreenBasis.SIGNATURE)
        assertEquals(0, called); assertEquals(t, r.target); assertFalse(r.usedJudge)
        assertFalse(needsJudge(ScreenBasis.SIGNATURE, "앱 알림", t))
    }

    @Test fun j03_화면과_대상을_고르고_대상은_fuzzy() {
        val r = applyJudge(elements, maps, "앱 알림 켜기", null, null, fixed("화면=B 줄=2"))
        assertEquals("settings.notifications", r.screen?.screenId)
        assertEquals("앱 알림", r.target?.element?.label)
        assertEquals(MatchKind.FUZZY, r.target?.match)
        assertTrue(r.usedJudge)
    }

    @Test fun j04_앵커가_하나도_안_보이는_화면은_받지_않는다() {
        // settings.home의 앵커는 이 화면에 하나도 없다 → LLM이 A라고 해도 버린다
        val r = applyJudge(elements, maps, "앱 알림 켜기", null, null, fixed("화면=A 줄=2"))
        assertNull(r.screen); assertNull(r.target)
    }

    @Test fun j05_화면을_모르면_대상도_받지_않는다() {
        val r = applyJudge(elements, maps, "앱 알림 켜기", null, null, fixed("화면=모름 줄=2"))
        assertNull(r.screen); assertNull(r.target)
    }

    @Test fun j06_화면은_규칙이_찾고_대상만_판단기가() {
        val r = applyJudge(elements, maps, "앱 알림 켜기", maps[1], null, fixed("화면=A 줄=2"))
        assertEquals("settings.notifications", r.screen?.screenId)   // 규칙 화면 유지 (판단기 화면 답 무시)
        assertEquals("앱 알림", r.target?.element?.label)
    }

    @Test fun j07_판단기_오류나_시간초과는_규칙_그대로() {
        val boom = LlmJudge { throw IllegalStateException("model") }
        val r = applyJudge(elements, maps, "앱 알림 켜기", null, null, boom)
        assertNull(r.screen); assertFalse(r.usedJudge)
        val timeout = applyJudge(elements, maps, "앱 알림 켜기", null, null, fixed(null))
        assertNull(timeout.screen); assertFalse(timeout.usedJudge)
    }

    // ---------- 12/02: 앵커 판정은 검산, 서명 판정은 그대로 ----------
    @Test fun j08_앵커_판정을_LLM이_근거있게_바꾸면_따른다() {
        // 규칙(앵커)은 홈이라 했지만 LLM은 알림 화면 — 알림 앵커("플래시 알림")가 실제로 보인다 → 알림 화면
        val r = applyJudge(elements, maps, null, maps[0], null, fixed("화면=B 줄=모름"), basis = ScreenBasis.ANCHOR)
        assertEquals("settings.notifications", r.screen?.screenId)
        assertTrue(r.overruled); assertTrue(r.usedJudge)
        assertTrue(needsJudge(ScreenBasis.ANCHOR, null, null))
    }

    @Test fun j09_앵커_판정에_LLM_답의_근거가_없으면_규칙_그대로() {
        // LLM이 홈이라 했지만 홈 앵커는 하나도 안 보인다 → 규칙(알림) 유지
        val r = applyJudge(elements, maps, null, maps[1], null, fixed("화면=A 줄=모름"), basis = ScreenBasis.ANCHOR)
        assertEquals("settings.notifications", r.screen?.screenId); assertFalse(r.overruled)
    }

    @Test fun j10_서명_판정은_LLM이_뒤집지_않고_대상만_묻는다() {
        var asked = ""
        val r = applyJudge(elements, maps, "앱 알림 켜기", maps[0], null, LlmJudge { asked = it; "화면=B 줄=2" },
            basis = ScreenBasis.SIGNATURE)
        assertEquals("settings.home", r.screen?.screenId); assertFalse(r.overruled)
        assertEquals("앱 알림", r.target?.element?.label); assertEquals(MatchKind.FUZZY, r.target?.match)
        assertFalse("화면 후보는 확정 화면 하나만", asked.contains("B: settings.notifications"))
    }

    @Test fun j11_근거_판단을_바꿔_끼울_수_있다() {
        // 트리 경로: 서명 1점 이상도 근거로 친다 (앵커가 하나도 없어도)
        val r = applyJudge(elements, maps, null, null, null, fixed("화면=A"), basis = ScreenBasis.NONE,
            evidence = { it.screenId == "settings.home" })
        assertEquals("settings.home", r.screen?.screenId)
    }

    @Test fun j12_맵_후보가_없으면_화면은_묻지_않는다() {
        var called = 0
        val r = applyJudge(elements, emptyList(), null, null, null, LlmJudge { called++; "화면=A" }, basis = ScreenBasis.NONE)
        assertEquals(0, called); assertNull(r.screen)
    }
}
