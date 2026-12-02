package com.screenguide.screen_guide.logic

// LLM 판단기의 순수 로직 (Android·모델 의존 없음 → JUnit으로 시험).
//
// 원칙
// - 화면 판정은 규칙이 무엇으로 정했는지(ScreenBasis)에 따라 LLM의 역할이 다르다 (12/02 결정).
//     SIGNATURE(트리 서명) → 확정. LLM은 화면을 손대지 않는다 (1B 모델보다 창 제목·클래스 일치가 확실하다)
//     ANCHOR(앵커 글자)    → LLM이 검산한다. 다르게 고르면 LLM 판정을 따른다 (근거가 1개 이상 보일 때)
//     NONE(모름)           → LLM이 맵 후보 안에서 판정한다
//   대상 찾기는 규칙이 못 찾았을 때만 LLM에 묻는다.
//   대상 앱이 업데이트됐는데 서버 맵이 아직 안 바뀐 사이(앵커가 어긋남)를 메우는 것이 목적이다.
// - 모델이 없거나 늦거나 이상한 답을 하면 규칙 결과 그대로.
// - LLM은 "고르기만" 한다: 화면은 기호(A, B, …) 중 하나, 대상은 줄 번호 중 하나, 아니면 "모름".
//   목록 밖의 답·형식이 틀린 답은 모두 모름으로 읽는다 → 없는 화면·없는 버튼을 지어낼 수 없다.
// - LLM이 고른 화면은 앵커가 1개 이상 실제로 보일 때만 받는다(규칙은 2개). 근거 없는 추측을 막는 안전장치.
// - LLM이 고른 대상은 match = fuzzy 로 내보낸다(계약 v1의 "확실하지 않음" 표시를 그대로 씀).

/** 판단기에 넘기는 화면 후보 하나. */
data class JudgeScreen(val screenId: String, val hints: List<String>)

/** 판단기 입력: 지금 화면의 줄, 화면 후보, (있으면) 찾을 버튼 글자. */
data class JudgeInput(val lines: List<String>, val screens: List<JudgeScreen>, val selector: String?)

/** 판단기 답. 모두 null이면 모름. lineIndex는 lines의 0부터 시작하는 번호. */
data class JudgeAnswer(val screenId: String?, val lineIndex: Int?) {
    companion object { val UNKNOWN = JudgeAnswer(null, null) }
}

/** 판단기 포트. 앱은 LiteRT-LM 구현을, 시험은 가짜를 쓴다. null = 이번엔 못 씀(모델 없음·바쁨·시간 초과·오류). */
fun interface LlmJudge {
    fun judge(prompt: String): String?
}

const val JUDGE_MAX_LINES = 40
const val JUDGE_MAX_LINE_CHARS = 40
const val JUDGE_MAX_HINTS = 5
private const val SCREEN_KEYS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"

/** 요소 목록과 맵으로 판단기 입력을 만든다. 줄 수·길이를 잘라 질문을 짧게 유지한다(느린 기기 대비). */
fun judgeInput(elements: List<UiElement>, maps: List<GuidanceMap>, selector: String?) = JudgeInput(
    lines = elements.take(JUDGE_MAX_LINES).map { it.label.take(JUDGE_MAX_LINE_CHARS) },
    screens = maps.take(SCREEN_KEYS.length).map { JudgeScreen(it.screenId, it.screenAnchors.take(JUDGE_MAX_HINTS)) },
    selector = selector,
)

/** 판단기 질문. 답 형식을 한 줄로 못박고, 목록 밖은 고를 수 없게 기호·번호로만 묻는다. */
fun judgePrompt(input: JudgeInput): String = buildString {
    appendLine("너는 스마트폰 화면 판단기다. 고르기만 하고 설명하지 않는다.")
    appendLine("1) [화면 후보] 중 지금 화면과 같은 것을 기호로 고른다. 맞는 것이 없으면 모름.")
    if (input.selector != null) appendLine("2) [지금 화면의 줄] 중 [찾을 버튼]과 같은 버튼의 줄 번호를 고른다. 없으면 모름.")
    appendLine()
    appendLine("[화면 후보]")
    input.screens.forEachIndexed { i, s -> appendLine("${SCREEN_KEYS[i]}: ${s.screenId} (보이는 글자: ${s.hints.joinToString(", ")})") }
    appendLine()
    appendLine("[지금 화면의 줄]")
    input.lines.forEachIndexed { i, l -> appendLine("${i + 1}: $l") }
    if (input.selector != null) { appendLine(); appendLine("[찾을 버튼] ${input.selector}") }
    appendLine()
    append("답은 한 줄로만: 화면=<기호 또는 모름> 줄=<번호 또는 모름>")
}

private val SCREEN_RE = Regex("""화면\s*[=:]\s*([A-Za-z]|모름)""")
private val LINE_RE = Regex("""줄\s*[=:]\s*(\d+|모름)""")

/** 판단기 답 읽기. 형식이 틀리거나 범위를 벗어나면 그 칸은 모름. */
fun parseJudge(text: String?, input: JudgeInput): JudgeAnswer {
    if (text.isNullOrBlank()) return JudgeAnswer.UNKNOWN
    val screen = SCREEN_RE.find(text)?.groupValues?.get(1)?.uppercase()?.let { k ->
        if (k == "모름") null else input.screens.getOrNull(SCREEN_KEYS.indexOf(k[0]))?.screenId
    }
    val line = if (input.selector == null) null else LINE_RE.find(text)?.groupValues?.get(1)?.let { n ->
        n.toIntOrNull()?.minus(1)?.takeIf { it in input.lines.indices }
    }
    return JudgeAnswer(screen, line)
}

/** 판단기가 돕고 난 최종 결과. */
data class JudgedResult(
    val screen: GuidanceMap?,
    val target: TargetMatch?,
    val usedJudge: Boolean,
    val overruled: Boolean = false,   // 앵커 판정을 LLM이 다른 화면으로 바꿨나 (로그용)
)

/** 판단기를 불러야 하나 (불필요하면 뒤 스레드로 넘기지 않는다). */
fun needsJudge(basis: ScreenBasis, selector: String?, ruleTarget: TargetMatch?): Boolean =
    basis != ScreenBasis.SIGNATURE || (selector != null && ruleTarget == null)

/**
 * 규칙 결과에 판단기를 덧붙인다.
 * - 화면: [basis]에 따라 (위 원칙). 판단기가 고른 화면은 [evidence]가 참일 때만 받는다
 *   (기본: 앵커 1개 이상 보임. 트리 경로는 서명 1점 이상도 근거로 친다).
 * - 대상: 규칙이 못 찾았을 때만. 판단기가 고른 줄은 fuzzy로 표시한다.
 * - 판단기가 null(못 씀)을 주면 규칙 결과 그대로.
 * - 화면을 끝내 모르면 대상도 받지 않는다 (화면 없이 단계 안내는 없다).
 * - 화면이 바뀌면 규칙 대상은 그대로 둔다 (대상 찾기는 화면과 따로 같은 줄 목록에서 한다).
 */
fun applyJudge(
    elements: List<UiElement>,
    maps: List<GuidanceMap>,
    selector: String?,
    ruleScreen: GuidanceMap?,
    ruleTarget: TargetMatch?,
    judge: LlmJudge?,
    basis: ScreenBasis = if (ruleScreen == null) ScreenBasis.NONE else ScreenBasis.ANCHOR,
    evidence: (GuidanceMap) -> Boolean = { matchedAnchors(elements, it.screenAnchors) >= 1 },
): JudgedResult {
    val askScreen = basis != ScreenBasis.SIGNATURE && maps.isNotEmpty()
    val needTarget = selector != null && ruleTarget == null
    if (judge == null || elements.isEmpty() || (!askScreen && !needTarget)) return JudgedResult(ruleScreen, ruleTarget, false)

    val input = judgeInput(elements, if (askScreen) maps else listOfNotNull(ruleScreen), if (needTarget) selector else null)
    val raw = try { judge.judge(judgePrompt(input)) } catch (e: Exception) { null }
        ?: return JudgedResult(ruleScreen, ruleTarget, false)
    val ans = parseJudge(raw, input)

    val picked = if (!askScreen) null
        else ans.screenId?.let { id -> maps.firstOrNull { it.screenId == id } }?.takeIf(evidence)
    // 앵커 판정은 LLM이 근거 있게 다른 화면을 고를 때만 바꾼다. LLM이 모름·근거 없음이면 규칙 그대로.
    val screen = picked ?: ruleScreen
    val overruled = ruleScreen != null && picked != null && picked.screenId != ruleScreen.screenId
    val target = ruleTarget ?: if (screen == null || !needTarget) null else ans.lineIndex?.let {
        TargetMatch(elements[it], MatchKind.FUZZY)
    }
    return JudgedResult(screen, target, true, overruled)
}
