package com.screenguide.screen_guide

import com.screenguide.screen_guide.logic.Box
import com.screenguide.screen_guide.logic.GuidanceMap
import com.screenguide.screen_guide.logic.PiiHit
import com.screenguide.screen_guide.logic.TargetMatch
import com.screenguide.screen_guide.logic.TreeSignature
import com.screenguide.screen_guide.logic.UiElement

// 채널 screen_guide/analyze 의 요청·응답 형식 (계약 v1 결정 1, 협업규격_최종 3.3, lib/shared/contracts/analysis.dart).
// Android 의존이 없어서 JUnit이 contract_fixtures/analyze/ 예시 파일로 직접 확인한다.
//
// 트리 경로용 칸은 모두 선택이다. 없으면 기존 v1 요청과 똑같이 해석하고(사진 경로), 응답 형식은 바뀌지 않는다.
//   요청.treePath                         접근성 서비스가 저장한 트리 파일
//   요청.target.viewId / target.desc      트리에서 찾을 버튼 ID / 아이콘 설명
//   요청.guidance.screens[].tree          {titles, activities, viewIds} 트리 서명
//   요청.guidance.packageName             (기존 칸) 트리 경로에서 찍은 앱과 다르면 맵 화면을 후보로 쓰지 않는다
//   요청.guidance.screens[].packageName   (12/04 추가) 그 화면이 속한 앱. 맵에 앱이 여럿이면 조각 칸이 비므로 화면마다 이것으로 가른다
//   응답.hint                             숨은 구역 안내 한 문장 (없으면 키 자체를 뺀다)

data class AnalyzeRequest(
    val requestId: String,
    val imagePath: String,
    val screens: List<GuidanceMap>,
    val selector: String?,          // 요청에 target이 없으면 null → 대상 찾기를 하지 않는다
    val treePath: String? = null,
    val targetViewId: String? = null,
    val targetDesc: String? = null,
    val packageName: String? = null,   // 맵 조각의 앱. 비었으면 null (앱을 가리지 않음)
)

data class AnalyzeResult(
    val requestId: String,
    val width: Int,
    val height: Int,
    val screenId: String?,
    val elements: List<UiElement>,
    val target: TargetMatch?,
    val pii: List<PiiHit>,
    val regexOk: Boolean,
    val mlkitOk: Boolean,
    val ocrMs: Long,
    val totalMs: Long,
    val hint: String? = null,
)

object ChannelCodec {
    const val NO_PATH = "NO_PATH"
    const val IMAGE_READ_FAILED = "IMAGE_READ_FAILED"
    const val ANALYSIS_FAILED = "ANALYSIS_FAILED"

    /** 채널이 준 인자를 요청으로 해석한다. 형식이 틀리면(필수 키 누락·타입 불일치·빈 imagePath) null. */
    fun decode(args: Any?): AnalyzeRequest? {
        val m = args as? Map<*, *> ?: return null
        val requestId = m["requestId"] as? String ?: return null
        val imagePath = (m["imagePath"] as? String)?.takeIf { it.isNotBlank() } ?: return null
        val guidance = m["guidance"] as? Map<*, *> ?: return null
        val screens = (guidance["screens"] as? List<*> ?: return null).map { s ->
            val sm = s as? Map<*, *> ?: return null
            val id = sm["screenId"] as? String ?: return null
            val anchors = strings(sm["anchors"]) ?: return null
            val tree = when (val t = sm["tree"]) {
                null -> TreeSignature()
                is Map<*, *> -> TreeSignature(
                    titles = optStrings(t["titles"]) ?: return null,
                    activities = optStrings(t["activities"]) ?: return null,
                    viewIds = optStrings(t["viewIds"]) ?: return null,
                )
                else -> return null
            }
            val pkg = when (val p = sm["packageName"]) {
                null -> null
                is String -> p.takeIf { it.isNotBlank() }
                else -> return null
            }
            GuidanceMap(id, anchors, tree, pkg)
        }
        var selector: String? = null
        var viewId: String? = null
        var desc: String? = null
        when (val t = m["target"]) {
            null -> {}
            is Map<*, *> -> {
                selector = optString(t["selector"]) ?: return null
                viewId = optString(t["viewId"]) ?: return null
                desc = optString(t["desc"]) ?: return null
                // 셋 다 비면 찾을 게 없는 target → 형식 오류 (기존: selector 필수)
                if (selector.isEmpty() && viewId.isEmpty() && desc.isEmpty()) return null
            }
            else -> return null
        }
        val treePath = when (val p = m["treePath"]) {
            null -> null
            is String -> p.takeIf { it.isNotBlank() }
            else -> return null
        }
        val packageName = when (val p = guidance["packageName"]) {
            null -> null
            is String -> p.takeIf { it.isNotBlank() }
            else -> return null
        }
        return AnalyzeRequest(requestId, imagePath, screens,
            selector?.ifEmpty { null }, treePath, viewId?.ifEmpty { null }, desc?.ifEmpty { null }, packageName)
    }

    /** 필수 문자열 목록. 목록이 아니거나 문자열이 아닌 항목이 있으면 null. */
    private fun strings(x: Any?): List<String>? = (x as? List<*>)?.map { it as? String ?: return null }

    /** 선택 문자열 목록. 없으면 빈 목록, 형식이 틀리면 null. */
    private fun optStrings(x: Any?): List<String>? = if (x == null) emptyList() else strings(x)

    /** 선택 문자열. 없으면 "", 문자열이 아니면 null. */
    private fun optString(x: Any?): String? = when (x) { null -> ""; is String -> x; else -> null }

    /** 형식이 틀린 요청에서도 돌려줄 수 있으면 requestId를 돌려준다. */
    fun requestIdOf(args: Any?): String = ((args as? Map<*, *>)?.get("requestId") as? String) ?: ""

    fun encode(r: AnalyzeResult): Map<String, Any?> = mutableMapOf<String, Any?>(
        "requestId" to r.requestId,
        "status" to "ok",
        "errorCode" to null,
        "imageSize" to mapOf("w" to r.width, "h" to r.height),
        "screenId" to r.screenId,
        "elements" to r.elements.map { mapOf("label" to it.label, "box" to box(it.box)) },
        "target" to r.target?.let {
            mapOf("label" to it.element.label, "box" to box(it.element.box), "match" to it.match.wire)
        },
        "pii" to r.pii.map { mapOf("type" to it.type, "masked" to it.masked, "elementIndex" to it.elementIndex) },
        "piiEngine" to mapOf("regex" to status(r.regexOk), "mlkit" to status(r.mlkitOk)),
        "timingMs" to mapOf("ocr" to r.ocrMs, "total" to r.totalMs),
    ).apply { if (r.hint != null) put("hint", r.hint) }

    /** 실패도 예외가 아니라 응답 본문으로 알린다 (response_error.json 모양). */
    fun error(requestId: String, code: String): Map<String, Any?> = mapOf(
        "requestId" to requestId,
        "status" to "error",
        "errorCode" to code,
        "imageSize" to null,
        "screenId" to null,
        "elements" to emptyList<Any>(),
        "target" to null,
        "pii" to emptyList<Any>(),
        "piiEngine" to null,
        "timingMs" to null,
    )

    private fun box(b: Box) = listOf(b.left, b.top, b.right, b.bottom)
    private fun status(ok: Boolean) = if (ok) "ok" else "failed"
}
