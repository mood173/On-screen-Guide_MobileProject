package com.screenguide.screen_guide

import com.google.gson.Gson
import com.screenguide.screen_guide.logic.*
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

// 에뮬레이터(Android 17, 한국어, 3버튼 탐색)에서 접근성 서비스로 실제로 찍은 설정 앱 트리 5장 + 런처 1장으로
// 트리 경로(B)를 확인한다. 파일: src/test/resources/tree/ (원본: docs/MinJun/map_capture/tree, 2026-12-01)
class TreeCaptureTest {

    // ---------- 트리 파일 읽기 (Android의 org.json 대신 gson, TreeJson과 같은 형식) ----------
    private fun load(name: String): TreeCapture {
        val text = javaClass.getResource("/tree/$name.json")!!.readText(Charsets.UTF_8)
        @Suppress("UNCHECKED_CAST")
        val o = Gson().fromJson(text, Map::class.java) as Map<String, Any?>
        val nodes = (o["nodes"] as List<Map<String, Any?>>).map { n ->
            val b = (n["box"] as List<Double>).map { it.toInt() }
            TreeNode(n["text"] as String?, n["desc"] as String?, n["viewId"] as String?, n["className"] as String?,
                Box(b[0], b[1], b[2], b[3]), n["clickable"] as Boolean, n["visible"] as Boolean, (n["depth"] as Double).toInt())
        }
        return TreeCapture(o["packageName"] as String, o["activity"] as String?, o["windowTitle"] as String?, nodes)
    }

    // ---------- 설정 앱 맵: 앵커는 settings_v1.json 그대로, 트리 서명은 이번에 찍은 값 ----------
    private val home = "com.android.settings.homepage.SettingsHomepageActivity"
    private val sub = "com.android.settings.SubSettings"
    private fun map(id: String, anchors: List<String>, title: String, act: String) =
        GuidanceMap(id, anchors, TreeSignature(titles = listOf(title), activities = listOf(act)))

    private val maps = listOf(
        map("settings.home", listOf("모바일, Wi-Fi, 핫스팟", "블루투스, 페어링", "알림 기록, 대화", "어두운 테마, 글꼴 크기, 터치",
            "색상, 테마 아이콘, 앱 그리드", "언어, 동작, 시간", "앱 보안, 기기 잠금, 권한", "로그인 및 자동 완성 추천",
            "데이터 백업, 다른 기기에서 데이터 복사"), "설정", home),
        map("settings.display", listOf("취침 시작 시 사용 설정됩니다.", "탐색 모드", "동작 탐색", "화면 보호기"), "디스플레이 및 터치", sub),
        map("settings.text_size", listOf("크기 옵션", "스타일 옵션", "텍스트를 확대 또는 축소", "텍스트 굵게 표시"), "디스플레이 크기 및 텍스트", sub),
        map("settings.notifications", listOf("잠금 화면에 알림 표시", "알림을 읽을 수 있는 앱과 기기 제어", "알림 쿨다운", "플래시 알림"), "알림", sub),
        map("settings.battery", listOf("배터리 사용량", "절전 모드", "배터리 위젯", "배터리 잔량 비율"), "배터리", sub),
    )
    private val anchorsOnly = maps.map { GuidanceMap(it.screenId, it.screenAnchors) }

    private val cases = listOf(
        "settings_home" to "settings.home",
        "settings_display" to "settings.display",
        "settings_text_size" to "settings.text_size",
        "settings_notifications" to "settings.notifications",
        "settings_battery" to "settings.battery",
    )

    // ---------- 화면 식별 ----------
    @Test fun r01_트리_서명으로_다섯_화면_모두_식별() {
        for ((file, want) in cases) assertEquals(file, want, identifyScreenByTree(load(file), maps)?.screenId)
    }

    @Test fun r02_하위_화면은_모두_SubSettings라_클래스만으로는_모름() {
        for ((file, _) in cases.drop(1)) {
            val c = load(file).copy(windowTitle = null)
            assertNull(file, identifyScreenByTree(c, maps))
        }
    }

    @Test fun r03_서명이_없어도_기존_앵커가_트리_글자로_식별() {
        for ((file, want) in cases) {
            val c = load(file)
            assertEquals(file, want, identifyScreenWithTree(c, treeElements(c.nodes), anchorsOnly)?.screenId)
        }
    }

    @Test fun r04_런처_화면은_모름() {
        val c = load("launcher_home")
        assertNull(identifyScreenWithTree(c, treeElements(c.nodes), maps))
    }

    // ---------- 대상 찾기 (맵의 단계 선택자) ----------
    private fun target(file: String, t: TreeTarget) = findTargetInTree(load(file).nodes, t)

    @Test fun t01_홈_디스플레이_및_터치는_줄_전체를_짚는다() {
        val m = target("settings_home", TreeTarget("디스플레이 및 터치", viewId = "android:id/title"))
        assertEquals(MatchKind.EXACT, m?.match)
        assertEquals(Box(0, 305, 1080, 468), m?.element?.box)   // 글자 상자(221..553)가 아니라 눌리는 줄
    }

    @Test fun t02_단계_선택자_다섯개() {
        assertNotNull(target("settings_display", TreeTarget("디스플레이 크기 및 텍스트", viewId = "android:id/title")))
        assertNotNull(target("settings_text_size", TreeTarget("글꼴 크기", viewId = "android:id/title")))
        assertNotNull(target("settings_notifications", TreeTarget("개별 앱의 알림 제어")))
        assertNotNull(target("settings_battery", TreeTarget("절전 모드", viewId = "android:id/title")))
    }

    @Test fun t03_사진에서_fuzzy로_틀렸던_앱_알림이_트리에서는_정확히() {
        // OCR 경로에서는 notif_2 캡처의 제목 "← 알림"이 "앱 알림"으로 fuzzy 잡혔다(ai_log 11/12). 트리에는 제목이 따로 있다.
        val m = target("settings_notifications", TreeTarget("앱 알림", viewId = "android:id/title"))
        assertEquals(MatchKind.EXACT, m?.match)
        assertEquals("앱 알림", m?.element?.label)
    }

    @Test fun t04_글자없는_아이콘_버튼_뒤로가기() {
        val m = target("settings_battery", TreeTarget(null, desc = "위로 탐색"))
        assertEquals(Box(42, 74, 189, 221), m?.element?.box)
    }

    @Test fun t05_사진에서_흔들린_글자가_트리에서는_그대로() {
        // OCR에서 "켬/시계"→"컴/시계", "모든 것을 확대 또는 축소"→"…또는 소"로 읽혀 앵커에서 뺐던 글자
        assertNotNull(target("settings_display", TreeTarget("켬/시계")))
        assertNotNull(target("settings_text_size", TreeTarget("모든 것을 확대 또는 축소")))
    }

    // ---------- 12/02: 무엇으로 정했나 (LLM이 손댈지 정하는 값) ----------
    @Test fun b01_서명이_있으면_SIGNATURE_없으면_ANCHOR_런처는_NONE() {
        for ((file, want) in cases) {
            val c = load(file)
            assertEquals(file, ScreenPick(maps.first { it.screenId == want }, ScreenBasis.SIGNATURE),
                pickScreenWithTree(c, treeElements(c.nodes), maps))
            assertEquals(file, ScreenBasis.ANCHOR, pickScreenWithTree(c, treeElements(c.nodes), anchorsOnly).basis)
        }
        val l = load("launcher_home")
        assertEquals(ScreenPick(null, ScreenBasis.NONE), pickScreenWithTree(l, treeElements(l.nodes), maps))
    }

    @Test fun b02_다른_앱을_찍으면_설정_맵은_후보가_아니다() {
        assertEquals(0, screensForApp(load("launcher_home"), "com.android.settings", maps).size)
        assertEquals(maps, screensForApp(load("settings_home"), "com.android.settings", maps))
        assertEquals(maps, screensForApp(load("launcher_home"), null, maps))   // 맵에 앱이 없으면 가리지 않음
    }

    // ---------- 12/04: 맵에 앱이 둘일 때 화면 단위로 가른다 (맵 조각의 앱 칸은 빈 값 → null) ----------
    private val nmapHome = GuidanceMap("nmap.home", listOf("네이버지도 검색", "전국 트렌드", "저장 많은", "리뷰 급증", "길찾기 많은"),
        packageName = "com.nhn.android.nmap")
    private val twoApps = maps.map { it.copy(packageName = "com.android.settings") } + nmapHome

    @Test fun b04_앱이_둘인_맵에서_설정을_찍으면_설정_화면만() {
        val c = load("settings_battery")
        val left = screensForApp(c, null, twoApps)
        assertEquals(maps.map { it.screenId }, left.map { it.screenId })
        assertEquals("settings.battery", pickScreenWithTree(c, treeElements(c.nodes), left).screen?.screenId)
    }

    @Test fun b05_앱이_둘인_맵에서_다른_앱을_찍으면_후보가_없다() {
        val c = load("launcher_home")
        assertEquals(0, screensForApp(c, null, twoApps).size)
        assertNull(pickScreenWithTree(c, treeElements(c.nodes), screensForApp(c, null, twoApps)).screen)
    }

    @Test fun b06_화면에_앱이_없으면_맵_조각의_앱을_따른다() {
        val c = load("settings_home")
        assertEquals(maps, screensForApp(c, "com.android.settings", maps))               // 예전 요청 그대로
        assertEquals(0, screensForApp(c, "com.nhn.android.nmap", maps).size)
        // 화면에 적힌 앱이 맵 조각의 앱보다 먼저다: 조각이 찍은 앱과 같아도 화면의 앱이 다르면 뺀다
        val launcher = load("launcher_home")
        assertEquals(0, screensForApp(launcher, launcher.packageName, listOf(nmapHome)).size)
    }

    // ---------- 12/02: 숨은 구역 안내 (실제 캡처) ----------
    @Test fun h01_홈에서_위로_스크롤된_알림은_위쪽에_있다고_알린다() {
        val nodes = load("settings_home").nodes
        val t = TreeTarget("알림", viewId = "android:id/title")
        assertNull("사진(보이는 노드)에는 없다", findTargetInTree(nodes, t))
        assertEquals("지금 화면에는 안 보이지만 위쪽에 「알림」 항목이 있어요. 화면을 아래로 내려 주세요.", hiddenHint(nodes, t))
    }

    @Test fun h02_홈에서_아래로_밀린_항목은_아래쪽() {
        val nodes = load("settings_home").nodes
        val t = TreeTarget("긴급 SOS, 의료 정보, 알림")
        assertEquals("지금 화면에는 안 보이지만 아래쪽에 「긴급 SOS, 의료 정보, 알림」 항목이 있어요. 화면을 위로 밀어 주세요.",
            hiddenHint(nodes, t))
    }

    @Test fun h03_접힌_제목처럼_방향을_모르면_지어내지_않는다() {
        // 배터리 화면의 "배터리"는 크기 0으로 접힌 제목 [210,108,210,186] → 위치를 모르니 안내 없음
        assertNull(hiddenHint(load("settings_battery").nodes, TreeTarget("배터리", viewId = "android:id/title")))
    }

    @Test fun h04_트리에도_없는데_더보기_버튼도_없으면_안내_없음() {
        assertNull(hiddenHint(load("settings_battery").nodes, TreeTarget("없는 메뉴")))
    }

    @Test fun h05_트리에_없고_더보기_버튼이_보이면_더보기를_알린다() {
        val more = TreeNode(null, "옵션 더보기", null, "android.widget.ImageButton", Box(950, 100, 1060, 200), true, true, 3)
        val nodes = load("settings_battery").nodes + more
        assertEquals("지금 화면에서 「없는 메뉴」 항목을 찾지 못했어요. ⋮(더보기)를 누르면 메뉴가 더 나와요. 그 안에 있을 수 있어요.",
            hiddenHint(nodes, TreeTarget("없는 메뉴")))
    }

    @Test fun h06_옆_페이지는_넘기라고_알린다() {
        assertEquals(Offscreen.RIGHT, offscreenSide(Box(1200, 300, 1500, 400), 1080, 2274))
        assertEquals(Offscreen.LEFT, offscreenSide(Box(-500, 300, -100, 400), 1080, 2274))
        assertNull(offscreenSide(Box(210, 108, 210, 186), 1080, 2274))
    }
}
