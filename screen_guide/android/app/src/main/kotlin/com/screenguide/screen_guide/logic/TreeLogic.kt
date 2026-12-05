package com.screenguide.screen_guide.logic

// 접근성 UI 트리 경로의 로직 (A 수집 → B 분석).
// GuideLogic.kt와 같이 Android 의존이 없다. AccessibilityNodeInfo는 NodeView로 감싸 넘기고,
// JSON 읽고 쓰기(org.json)는 Android 쪽 TreeJson.kt가 한다. 그래서 JVM 단위 시험(TreeLogicTest)이 그대로 돈다.
//
// 사진 경로(OCR → 앵커)는 지우지 않는다. 트리가 있으면 트리 단서를 먼저 쓰고, 모자라면 기존 규칙으로 넘어간다.

// ---------- A. 수집: 트리 한 장 ----------

/** 트리 노드 하나. 위치(box)는 기기 화면 좌표이고, 같은 순간 찍은 스크린샷과 크기가 같다. */
data class TreeNode(
    val text: String?,            // 화면에 보이는 글자
    val desc: String?,            // 아이콘 설명 (contentDescription), 예: "뒤로 이동"
    val viewId: String?,          // 버튼 ID (viewIdResourceName), 예: "android:id/title"
    val className: String?,       // 위젯 종류, 예: "android.widget.TextView"
    val box: Box,
    val clickable: Boolean,
    val visible: Boolean,         // isVisibleToUser
    val depth: Int,
)

/** 접근성 버튼을 누른 순간의 트리. packageName·activity·windowTitle은 화면 식별의 단서다. */
data class TreeCapture(
    val packageName: String,
    val activity: String?,        // 마지막 화면 바뀜 이벤트의 클래스 이름 (예: com.android.settings.SubSettings)
    val windowTitle: String?,     // 활성 창 제목
    val nodes: List<TreeNode>,
)

/** 트리를 걷기 위한 최소 모양. 앱에서는 AccessibilityNodeInfo를, 시험에서는 가짜 노드를 감싼다. */
interface NodeView {
    val text: String?
    val desc: String?
    val viewId: String?
    val className: String?
    val box: Box
    val clickable: Boolean
    val visible: Boolean
    val childCount: Int
    fun child(i: Int): NodeView?
}

/** 노드가 이보다 많으면 자른다. 화면 한 장에 이 정도면 충분하고, 무한히 깊은 트리를 막는다. */
const val MAX_TREE_NODES = 600

/**
 * 트리를 앞에서부터(부모 → 자식) 걸어 노드 목록으로 편다.
 * 글자도, 아이콘 설명도, 버튼 ID도 없고 눌리지도 않는 노드(빈 틀)는 버린다. 그 아래 자식은 계속 본다.
 */
fun collectNodes(root: NodeView, maxNodes: Int = MAX_TREE_NODES): List<TreeNode> {
    val out = mutableListOf<TreeNode>()
    fun walk(n: NodeView, depth: Int) {
        if (out.size >= maxNodes) return
        val useful = !n.text.isNullOrBlank() || !n.desc.isNullOrBlank() || !n.viewId.isNullOrBlank() || n.clickable
        if (useful) out += TreeNode(n.text, n.desc, n.viewId, n.className, n.box, n.clickable, n.visible, depth)
        for (i in 0 until n.childCount) {
            val c = n.child(i) ?: continue
            walk(c, depth + 1)
            if (out.size >= maxNodes) return
        }
    }
    walk(root, 0)
    return out
}

// ---------- 사진과 트리 짝짓기 ----------
// ■로 찍은 스크린샷은 갤러리에 저장되고, 사용자가 나중에 "갤러리에서 선택"으로 고른다.
// 갤러리 입력은 원본 바이트를 그대로 앱 복사본으로 저장하므로, 바이트 지문(SHA-256)이 같으면 같은 순간의 트리다.
// 사진을 편집·자르면 지문이 달라져 트리를 못 찾고, 그때는 사진(OCR) 경로로 간다.

/** 사진 바이트의 지문 (SHA-256, 소문자 16진수). */
fun contentKey(bytes: ByteArray): String =
    java.security.MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

/** 지문으로 정한 트리 파일 이름. */
fun treeFileName(key: String) = "tree_$key.json"

// ---------- B. 분석: 트리 → 기존 흐름 ----------

/** 노드가 화면에 보여 주는 이름. 글자가 있으면 글자, 없으면 아이콘 설명. */
fun TreeNode.label(): String? = text?.trim()?.takeIf { it.isNotEmpty() } ?: desc?.trim()?.takeIf { it.isNotEmpty() }

private fun Box.isEmpty() = right <= left || bottom <= top

/**
 * 트리 노드를 기존 요소 목록(UiElement)으로 바꾼다. 여기서부터 화면 식별·대상 찾기·개인정보는 기존 코드를 그대로 쓴다.
 * 보이지 않는 노드, 이름 없는 노드, 크기 0인 노드는 뺀다. 같은 이름·같은 위치가 겹치면(부모와 자식이 같은 글자) 하나만 남긴다.
 * 정렬은 OCR 경로와 같다(위 → 왼쪽).
 */
fun treeElements(nodes: List<TreeNode>): List<UiElement> =
    nodes.asSequence()
        .filter { it.visible && !it.box.isEmpty() }
        .mapNotNull { n -> n.label()?.let { UiElement(it, n.box) } }
        .distinctBy { it.label to it.box }
        .sortedWith(compareBy({ it.box.top }, { it.box.left }))
        .toList()

/** 맵에 적어 둔 화면의 트리 서명. 칸은 모두 선택이고, 비어 있으면 그 화면은 트리로 식별하지 않는다(앵커로 넘어감). */
data class TreeSignature(
    val titles: List<String> = emptyList(),      // 창 제목
    val activities: List<String> = emptyList(),  // 화면 클래스 이름
    val viewIds: List<String> = emptyList(),     // 이 화면에만 있는 버튼 ID
) {
    fun isEmpty() = titles.isEmpty() && activities.isEmpty() && viewIds.isEmpty()
}

/** 트리 서명이 이 점수 이상이어야 화면으로 인정한다. 단서 하나(예: 클래스 이름만)로는 확정하지 않는다. */
const val TREE_MIN_SCORE = 2

/**
 * 트리 서명 점수. 창 제목 일치 2점, 화면 클래스 일치 1점, 보이는 버튼 ID 하나당 1점.
 * 제목이 가장 강한 단서라 2점이다. 설정 앱처럼 하위 화면 여러 개가 같은 클래스(SubSettings)를 쓰면 클래스만으로는 못 가른다.
 */
fun treeScore(capture: TreeCapture, sig: TreeSignature): Int {
    if (sig.isEmpty()) return 0
    var score = 0
    val title = capture.windowTitle?.let(::norm)
    if (title != null && sig.titles.any { norm(it) == title }) score += 2
    if (capture.activity != null && capture.activity in sig.activities) score += 1
    val seen = capture.nodes.filter { it.visible }.mapNotNull { it.viewId }.toSet()
    score += sig.viewIds.distinct().count { it in seen }
    return score
}

/**
 * 트리로 화면 식별. 서명이 있는 화면 중 TREE_MIN_SCORE 이상이고 점수가 가장 높은 화면이 하나일 때만 고른다.
 * 동점이거나 기준 미만이면 null → 호출하는 쪽이 기존 앵커 식별(identifyScreen)로 넘어간다.
 */
fun identifyScreenByTree(capture: TreeCapture, maps: List<GuidanceMap>): GuidanceMap? {
    var best: GuidanceMap? = null
    var bestN = TREE_MIN_SCORE - 1
    var tie = false
    for (m in maps) {
        val n = treeScore(capture, m.tree)
        if (n > bestN) { best = m; bestN = n; tie = false }
        else if (n == bestN && best != null) tie = true
    }
    return if (tie) null else best
}

/** 트리 경로의 화면 식별: 트리 서명 → (없거나 모르면) 기존 앵커. */
fun identifyScreenWithTree(capture: TreeCapture, elements: List<UiElement>, maps: List<GuidanceMap>): GuidanceMap? =
    pickScreenWithTree(capture, elements, maps).screen

/** 화면을 무엇으로 정했나. LLM 판단기가 이 값을 보고 손댈지 정한다 (JudgeLogic.applyJudge). */
enum class ScreenBasis {
    SIGNATURE,   // 트리 서명(창 제목·화면 클래스) — 확정. LLM이 뒤집지 않는다
    ANCHOR,      // 앵커 글자 2개 이상 — LLM이 검산하고, 다르면 LLM 판정(근거가 보일 때)
    NONE,        // 모름 — LLM이 맵 후보 안에서 판정
}

data class ScreenPick(val screen: GuidanceMap?, val basis: ScreenBasis)

/** 트리 경로: 서명 → 앵커 순. 무엇으로 정했는지도 같이 돌려준다. */
fun pickScreenWithTree(capture: TreeCapture, elements: List<UiElement>, maps: List<GuidanceMap>): ScreenPick {
    identifyScreenByTree(capture, maps)?.let { return ScreenPick(it, ScreenBasis.SIGNATURE) }
    return pickScreenByAnchors(elements, maps)
}

/** 사진 경로: 앵커만. */
fun pickScreenByAnchors(elements: List<UiElement>, maps: List<GuidanceMap>): ScreenPick =
    identifyScreen(elements, maps)?.let { ScreenPick(it, ScreenBasis.ANCHOR) } ?: ScreenPick(null, ScreenBasis.NONE)

/**
 * ■로 찍은 앱과 다른 앱의 화면은 후보가 아니다 (처음 보는 앱 → 모름).
 * 화면마다 앱을 본다: 화면에 적힌 앱(GuidanceMap.packageName)이 있으면 그것, 없으면 맵 조각의 앱([packageName]).
 * 둘 다 없으면(앱을 모름) 그 화면은 가리지 않는다.
 * 12/04: 맵에 앱이 둘(설정·네이버지도)이 되면서 맵 조각의 앱 칸이 비어 거르기가 꺼졌던 것을 화면 단위로 고침.
 */
fun screensForApp(capture: TreeCapture, packageName: String?, maps: List<GuidanceMap>): List<GuidanceMap> =
    maps.filter { m ->
        val app = m.packageName ?: packageName
        app == null || app == capture.packageName
    }

/**
 * 누를 자리. 글자 노드는 보통 눌리는 줄(부모) 안에 들어 있으니, 그 노드를 품는 눌리는 노드 중 가장 작은 것의 상자를 쓴다.
 * 없으면 노드 자기 상자.
 */
fun tapBox(node: TreeNode, nodes: List<TreeNode>): Box =
    nodes.asSequence()
        .filter { it.clickable && it.visible && contains(it.box, node.box) }
        .minByOrNull { (it.box.right - it.box.left).toLong() * (it.box.bottom - it.box.top) }
        ?.box ?: node.box

private fun contains(outer: Box, inner: Box) =
    outer.left <= inner.left && outer.top <= inner.top && outer.right >= inner.right && outer.bottom >= inner.bottom

/** 맵의 단계가 트리에서 찾을 대상. selector는 기존 글자, viewId·desc는 트리 전용(선택). */
data class TreeTarget(val selector: String?, val viewId: String? = null, val desc: String? = null)

/**
 * 트리에서 대상 찾기. 확실한 단서부터 본다.
 * 1) 버튼 ID가 같은 보이는 노드가 하나 → exact
 * 2) 아이콘 설명이 같은 보이는 노드가 하나 → exact (글자 없는 아이콘 버튼, 예: "뒤로 이동")
 * 3) 기존 findTarget(글자 exact → 4자 이상 한 글자 차이 fuzzy)을 트리 요소에 그대로
 * 각 단계에서 둘 이상이면 null (어느 쪽인지 모름). 상자는 tapBox로 눌리는 줄 전체를 쓴다.
 */
fun findTargetInTree(nodes: List<TreeNode>, t: TreeTarget): TargetMatch? {
    val visible = nodes.filter { it.visible && !it.box.isEmpty() }
    fun hit(n: TreeNode) = TargetMatch(UiElement(n.label() ?: n.viewId ?: "", tapBox(n, nodes)), MatchKind.EXACT)

    if (!t.viewId.isNullOrBlank()) {
        val byId = visible.filter { it.viewId == t.viewId }
        if (byId.size == 1) return hit(byId[0])
        if (byId.size > 1) {
            // 같은 ID가 목록마다 반복되는 경우(예: android:id/title) → 글자로 하나를 고른다
            val s = t.selector?.let(::norm)
            val narrowed = if (s == null) emptyList() else byId.filter { it.label()?.let(::norm) == s }
            return if (narrowed.size == 1) hit(narrowed[0]) else null
        }
    }
    if (!t.desc.isNullOrBlank()) {
        val d = norm(t.desc)
        val byDesc = visible.filter { it.desc?.let(::norm) == d }
        if (byDesc.size == 1) return hit(byDesc[0])
        if (byDesc.size > 1) return null
    }
    val sel = t.selector ?: return null
    val m = findTarget(treeElements(nodes), sel) ?: return null
    // 찾은 요소를 노드로 되돌려 눌리는 줄 상자로 넓힌다
    val node = visible.firstOrNull { it.label() == m.element.label && it.box == m.element.box }
    return if (node == null) m else TargetMatch(UiElement(m.element.label, tapBox(node, nodes)), m.match)
}

// ---------- B. 숨은 구역 안내: 사진에는 안 보이지만 트리에는 있는 것 ----------
//
// 트리에는 화면 밖으로 스크롤된 항목, 옆 페이지 항목도 들어 있다(보임 = false).
// 안내할 대상이 사진에 없을 때, 트리에서 그 대상을 찾아 "어디에 있고 어떻게 여는지"를 한 문장으로 만든다.
// - 방향은 상자 위치로 정한다. 화면 밖 노드의 상자는 잘려서 위아래가 뒤집혀 오기도 한다
//   (예: 위로 스크롤된 줄 [221, 305, 299, -243], 아래 줄 [221, 2903, 615, 2274] — 실제 설정 앱 캡처).
// - 스크롤 목록은 앱이 화면 근처 항목만 트리에 넣는다. 그래서 대상이 트리에 아예 없을 수도 있다.
//   그때는 보이는 "더보기(⋮)" 버튼이 있으면 그 안에 있을 수 있다고만 알린다 (메뉴 안 내용은 열기 전엔 트리에 없다).
// - 글자를 지어내지 않는다: 문장에 넣는 이름은 맵의 선택자 또는 트리 노드의 글자 그대로다.

enum class Offscreen { ABOVE, BELOW, LEFT, RIGHT }

/**
 * 보이지 않는 노드가 보이는 영역의 어느 쪽 바깥에 있나. 판단할 수 없으면(가려졌거나 크기 0으로 접힌 제목 등) null.
 * 보이는 영역 = 보이는 노드 상자들의 가장 큰 오른쪽·아래쪽 (내비게이션 바를 뺀 실제 내용 영역).
 */
fun offscreenSide(b: Box, viewWidth: Int, viewHeight: Int): Offscreen? = when {
    b.top >= viewHeight -> Offscreen.BELOW
    b.bottom <= 0 || b.bottom < b.top -> Offscreen.ABOVE
    b.left >= viewWidth -> Offscreen.RIGHT
    b.right <= 0 || b.right < b.left -> Offscreen.LEFT
    else -> null
}

/** 보이는 노드 상자로 내용 영역 크기를 잡는다. 보이는 노드가 없으면 null. */
fun visibleArea(nodes: List<TreeNode>): Pair<Int, Int>? {
    val v = nodes.filter { it.visible && it.box.right > it.box.left && it.box.bottom > it.box.top }
    if (v.isEmpty()) return null
    return v.maxOf { it.box.right } to v.maxOf { it.box.bottom }
}

/** "더보기(⋮)"로 읽는 아이콘 설명. 설정 앱·구글 앱·삼성 앱에서 흔한 이름. */
private val MORE_DESCS = listOf("더보기", "옵션 더보기", "기타 옵션", "추가 옵션", "More options", "More")

private fun TreeNode.matches(t: TreeTarget): Boolean {
    if (!t.desc.isNullOrBlank() && desc?.let(::norm) == norm(t.desc)) return true
    val sel = t.selector?.let(::norm) ?: return false
    if (label()?.let(::norm) != sel) return false
    return t.viewId.isNullOrBlank() || viewId == null || viewId == t.viewId
}

/**
 * 대상이 사진(보이는 노드)에서 안 찾아졌을 때 부른다. 안내 한 문장, 또는 알릴 게 없으면 null.
 * - 대상이 트리에 숨어 있고 방향을 알면 → 그 방향과 여는 법
 * - 트리에 없고 보이는 "더보기" 버튼이 있으면 → 더보기 안에 있을 수 있음
 */
fun hiddenHint(nodes: List<TreeNode>, t: TreeTarget): String? {
    val (w, h) = visibleArea(nodes) ?: return null
    val name = t.selector?.takeIf { it.isNotBlank() } ?: t.desc?.takeIf { it.isNotBlank() } ?: return null
    val hidden = nodes.filter { !it.visible && it.matches(t) }
    val side = hidden.firstNotNullOfOrNull { offscreenSide(it.box, w, h) }
    if (side != null) return when (side) {
        Offscreen.BELOW -> "지금 화면에는 안 보이지만 아래쪽에 「$name」 항목이 있어요. 화면을 위로 밀어 주세요."
        Offscreen.ABOVE -> "지금 화면에는 안 보이지만 위쪽에 「$name」 항목이 있어요. 화면을 아래로 내려 주세요."
        Offscreen.RIGHT, Offscreen.LEFT -> "지금 화면에는 안 보이지만 옆 화면에 「$name」 항목이 있어요. 화면을 옆으로 넘겨 주세요."
    }
    if (hidden.isNotEmpty()) return null   // 트리에는 있지만 가려져 있음 → 방향을 모르니 지어내지 않는다
    val more = nodes.any { n -> n.visible && n.desc?.let { d -> MORE_DESCS.any { norm(it) == norm(d) } } == true }
    return if (more) "지금 화면에서 「$name」 항목을 찾지 못했어요. ⋮(더보기)를 누르면 메뉴가 더 나와요. 그 안에 있을 수 있어요." else null
}
