package com.screenguide.screen_guide

import com.screenguide.screen_guide.logic.*
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

// 접근성 UI 트리 경로(TreeLogic.kt) 단위 시험. 기기 없이 가짜 노드로 돈다.
class TreeLogicTest {

    // ---------- 가짜 노드 ----------
    private class Fake(
        override val text: String? = null,
        override val desc: String? = null,
        override val viewId: String? = null,
        override val className: String? = null,
        override val box: Box = Box(0, 0, 100, 50),
        override val clickable: Boolean = false,
        override val visible: Boolean = true,
        val kids: List<Fake> = emptyList(),
    ) : NodeView {
        override val childCount: Int get() = kids.size
        override fun child(i: Int): NodeView? = kids.getOrNull(i)
    }

    private fun node(text: String? = null, desc: String? = null, id: String? = null,
                     box: Box = Box(0, 0, 100, 50), click: Boolean = false, visible: Boolean = true) =
        TreeNode(text, desc, id, null, box, click, visible, 0)

    private fun cap(nodes: List<TreeNode>, title: String? = null, activity: String? = null) =
        TreeCapture("com.android.settings", activity, title, nodes)

    // ---------- A. collectNodes ----------
    @Test fun a01_빈_틀은_버리고_자식은_본다() {
        val root = Fake(kids = listOf(Fake(kids = listOf(Fake(text = "알림"), Fake(desc = "뒤로 이동")))))
        val out = collectNodes(root)
        assertEquals(listOf("알림", "뒤로 이동"), out.map { it.label() })
        assertEquals(listOf(2, 2), out.map { it.depth })
    }

    @Test fun a02_눌리는_틀은_남긴다() {
        val root = Fake(clickable = true, kids = listOf(Fake(text = "배터리")))
        assertEquals(2, collectNodes(root).size)
    }

    @Test fun a03_노드_수_제한() {
        val root = Fake(kids = List(50) { Fake(text = "줄 $it") })
        assertEquals(10, collectNodes(root, maxNodes = 10).size)
    }

    // ---------- B. treeElements ----------
    @Test fun b01_안보이는_노드_이름없는_노드_크기0은_뺀다() {
        val els = treeElements(listOf(
            node("보임", box = Box(0, 100, 50, 120)),
            node("숨김", visible = false),
            node(id = "android:id/icon"),
            node("크기0", box = Box(10, 10, 10, 10)),
        ))
        assertEquals(listOf("보임"), els.map { it.label })
    }

    @Test fun b02_글자가_없으면_아이콘_설명을_이름으로() {
        val els = treeElements(listOf(node(desc = "뒤로 이동")))
        assertEquals("뒤로 이동", els.single().label)
    }

    @Test fun b03_같은_이름_같은_위치는_하나로_위에서_아래로_정렬() {
        val b = Box(0, 300, 200, 350)
        val els = treeElements(listOf(node("아래", box = b), node("위", box = Box(0, 10, 50, 30)), node("아래", box = b)))
        assertEquals(listOf("위", "아래"), els.map { it.label })
    }

    // ---------- B. 화면 식별 ----------
    private val maps = listOf(
        GuidanceMap("settings.home", listOf("모바일, Wi-Fi, 핫스팟", "블루투스, 페어링"),
            TreeSignature(titles = listOf("설정"), activities = listOf("com.android.settings.Settings"))),
        GuidanceMap("settings.battery", listOf("배터리 사용량", "절전 모드"),
            TreeSignature(titles = listOf("배터리"), activities = listOf("com.android.settings.SubSettings"))),
        GuidanceMap("settings.notifications", listOf("알림 쿨다운", "플래시 알림"),
            TreeSignature(titles = listOf("알림"), activities = listOf("com.android.settings.SubSettings"))),
    )

    @Test fun s01_창_제목과_클래스로_식별() {
        val c = cap(emptyList(), title = "배터리", activity = "com.android.settings.SubSettings")
        assertEquals("settings.battery", identifyScreenByTree(c, maps)?.screenId)
    }

    @Test fun s02_같은_클래스만으로는_모름() {
        // SubSettings는 배터리·알림 둘 다 → 1점씩 동점이고 기준(2점) 미만
        val c = cap(emptyList(), title = null, activity = "com.android.settings.SubSettings")
        assertNull(identifyScreenByTree(c, maps))
    }

    @Test fun s03_트리로_모르면_기존_앵커로_넘어감() {
        val nodes = listOf(node("배터리 사용량", box = Box(0, 100, 300, 140)), node("절전 모드", box = Box(0, 200, 300, 240)))
        val c = cap(nodes, title = null, activity = null)
        assertNull(identifyScreenByTree(c, maps))
        assertEquals("settings.battery", identifyScreenWithTree(c, treeElements(nodes), maps)?.screenId)
    }

    @Test fun s04_버튼ID_점수() {
        val m = listOf(GuidanceMap("a.x", listOf("가", "나"), TreeSignature(viewIds = listOf("app:id/one", "app:id/two"))))
        val c = cap(listOf(node("1", id = "app:id/one"), node("2", id = "app:id/two")))
        assertEquals("a.x", identifyScreenByTree(c, m)?.screenId)
        val hidden = cap(listOf(node("1", id = "app:id/one"), node("2", id = "app:id/two", visible = false)))
        assertNull(identifyScreenByTree(hidden, m))   // 보이는 것 1개뿐 → 1점
    }

    @Test fun s05_서명이_없는_맵은_트리로_안_고름() {
        val m = listOf(GuidanceMap("a.x", listOf("가", "나")))
        assertNull(identifyScreenByTree(cap(emptyList(), title = "아무거나"), m))
    }

    // ---------- B. 대상 찾기 ----------
    private val row = Box(0, 400, 1080, 520)                      // 눌리는 줄 전체
    private val title = Box(200, 420, 600, 460)                    // 그 안의 글자
    private val nodes = listOf(
        node(click = true, box = row),
        node("배터리", id = "android:id/title", box = title),
        node(click = true, box = Box(0, 600, 1080, 720)),
        node("디스플레이 및 터치", id = "android:id/title", box = Box(200, 620, 700, 660)),
        node(desc = "뒤로 이동", click = true, box = Box(0, 80, 120, 200)),
    )

    @Test fun t01_같은_ID가_여럿이면_글자로_하나를_고른다() {
        val m = findTargetInTree(nodes, TreeTarget("배터리", viewId = "android:id/title"))
        assertNotNull(m); assertEquals(MatchKind.EXACT, m!!.match)
        assertEquals(row, m.element.box)   // 글자 상자가 아니라 눌리는 줄 전체
    }

    @Test fun t02_아이콘_버튼은_설명으로() {
        val m = findTargetInTree(nodes, TreeTarget(null, desc = "뒤로 이동"))
        assertEquals("뒤로 이동", m?.element?.label)
    }

    @Test fun t03_ID_설명이_없으면_기존_글자_규칙() {
        val m = findTargetInTree(nodes, TreeTarget("디스플레이 및 터치"))
        assertEquals(MatchKind.EXACT, m?.match)
        assertEquals(Box(0, 600, 1080, 720), m?.element?.box)
    }

    @Test fun t04_한글자_차이는_기존대로_4자이상만() {
        assertEquals(MatchKind.FUZZY, findTargetInTree(nodes, TreeTarget("디스플레이 및 터처"))?.match)
        assertNull(findTargetInTree(nodes, TreeTarget("배터라")))
    }

    @Test fun t05_안보이는_노드는_대상이_아니다() {
        val hidden = listOf(node(desc = "뒤로 이동", visible = false, box = Box(0, 0, 50, 50)))
        assertNull(findTargetInTree(hidden, TreeTarget(null, desc = "뒤로 이동")))
    }

    @Test fun t06_같은_설명_둘이면_모름() {
        val two = listOf(node(desc = "더보기", box = Box(0, 0, 50, 50)), node(desc = "더보기", box = Box(60, 0, 110, 50)))
        assertNull(findTargetInTree(two, TreeTarget(null, desc = "더보기")))
    }

    // ---------- 사진과 트리 짝짓기 ----------
    @Test fun k01_같은_바이트는_같은_지문_한바이트라도_다르면_다른_지문() {
        val a = byteArrayOf(1, 2, 3, 4)
        assertEquals(contentKey(a), contentKey(a.copyOf()))
        assertEquals(64, contentKey(a).length)
        assert(contentKey(a) != contentKey(byteArrayOf(1, 2, 3, 5)))
        assertEquals("tree_${contentKey(a)}.json", treeFileName(contentKey(a)))
    }

    // ---------- 기존 경로와 같은 개인정보 규칙 ----------
    @Test fun p01_트리_글자에도_같은_개인정보_규칙() {
        val els = treeElements(listOf(node("홍길동 010-1234-5678", box = Box(0, 100, 600, 140))))
        val hits = piiHits(els)
        assertEquals("휴대전화", hits.single().type)
        assertEquals(0, hits.single().elementIndex)
    }
}
