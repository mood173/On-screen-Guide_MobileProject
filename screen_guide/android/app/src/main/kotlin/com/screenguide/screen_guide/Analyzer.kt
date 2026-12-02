package com.screenguide.screen_guide

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.screenguide.screen_guide.logic.*
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.entityextraction.Entity
import com.google.mlkit.nl.entityextraction.EntityExtraction
import com.google.mlkit.nl.entityextraction.EntityExtractionParams
import com.google.mlkit.nl.entityextraction.EntityExtractionRemoteModel
import com.google.mlkit.nl.entityextraction.EntityExtractorOptions
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

// 보고서 4.5~4.7: 분석 경로는 두 갈래이고, 뒤 단계(화면 식별 → 대상 찾기 → 개인정보 → 응답)는 같다.
//
//   [트리 경로] 요청에 treePath가 있고 트리에 이름 있는 요소가 MIN_TREE_ELEMENTS개 이상
//       트리 파일 → treeElements → 화면: 트리 서명 → 앵커 / 대상: 버튼 ID → 아이콘 설명 → 글자
//   [사진 경로] 그 밖 (사진만 있음, 트리를 못 읽음, 그림으로 그린 화면 등) — 기존 그대로
//       ML Kit OCR(F02) → toUiElements → 화면: 앵커 / 대상: 글자
//
// 기기 안 LLM 판단기(JudgeLogic.kt)는 규칙이 화면을 무엇으로 정했는지(ScreenBasis)에 따라 쓴다 (12/02).
//   서명으로 확정 → 화면은 그대로 (대상을 못 찾았을 때만 묻는다)
//   앵커로 판정   → 검산. 근거 있게 다른 화면을 고르면 따른다
//   모름          → 맵 후보 안에서 고른다
// 판단기는 고르기만 하고, 못 쓰면(모델 없음·바쁨·시간 초과) 규칙 결과 그대로 간다.
//
// 트리 경로만 하는 것 (12/02)
//   - 맵 조각의 앱(packageName)과 ■로 찍은 앱이 다르면 맵 화면을 후보로 쓰지 않는다 → 처음 보는 앱은 모름
//   - 찾을 대상이 사진에 없으면, 트리에 숨어 있는 위치로 "어디에 있고 어떻게 여는지" 한 문장(hint)을 만든다
//
// 응답은 항상 ChannelCodec 의 계약 형식 Map 하나다 (성공이든 실패든).
class Analyzer(private val context: Context, private val judge: LiteRtLmJudge? = null) {
    private val tag = "ScreenGuide"
    private val recognizer = TextRecognition.getClient(KoreanTextRecognizerOptions.Builder().build())
    private val extractor = EntityExtraction.getClient(
        EntityExtractorOptions.Builder(EntityExtractorOptions.KOREAN).build())
    private val main = Handler(Looper.getMainLooper())
    private val modelManager = RemoteModelManager.getInstance()
    private val entityModel = EntityExtractionRemoteModel.Builder(EntityExtractorOptions.KOREAN).build()
    private val downloading = AtomicBoolean(false)
    private val judgeThread = Executors.newSingleThreadExecutor()

    init { judge?.warmUp() }

    companion object {
        // 모델이 있을 때 개체 추출을 기다리는 최대 시간. 기기에서 측정 전이라 어림값이다 (3초 목표 안).
        private const val ANNOTATE_LIMIT_MS = 1500L
        // 트리에서 이름 있는 요소가 이보다 적으면(그림으로 그린 화면, 웹뷰 등) 사진 OCR로 간다
        private const val MIN_TREE_ELEMENTS = 2
    }

    fun analyze(req: AnalyzeRequest, onDone: (Map<String, Any?>) -> Unit) {
        val t0 = SystemClock.elapsedRealtime()
        // 트리: 요청에 경로가 있으면 그것, 없으면 고른 사진의 지문으로 ■ 때 저장해 둔 트리를 찾는다
        val treeFile = req.treePath?.let { File(it) } ?: savedTreeFor(req.imagePath)
        val tree = treeFile?.let { TreeJson.read(it) }
        // 이 트리보다 먼저 찍힌 트리는 더 쓸 일이 없다 → 지운다 (원문을 오래 남기지 않음, 12/02)
        if (tree != null && req.treePath == null) try { treeFile?.let { GuideAccessibilityService.dropOlderThan(it) } } catch (e: Exception) {}
        val treeEls = tree?.let { treeElements(it.nodes) }.orEmpty()
        if (tree != null && treeEls.size >= MIN_TREE_ELEMENTS) analyzeTree(req, tree, treeEls, t0, onDone)
        else analyzePhoto(req, t0, onDone)
    }

    /** ■로 찍어 둔 트리 중 이 사진과 지문이 같은 것. 찍어 둔 게 없으면 사진을 읽지도 않는다. */
    private fun savedTreeFor(imagePath: String): File? = try {
        val dir = GuideAccessibilityService.captureDir(context.cacheDir)
        if (dir.listFiles().isNullOrEmpty()) null
        else File(dir, treeFileName(contentKey(File(imagePath).readBytes()))).takeIf { it.exists() }
    } catch (e: Exception) { null }

    // ---------- 트리 경로 ----------
    private fun analyzeTree(req: AnalyzeRequest, tree: TreeCapture, elements: List<UiElement>, t0: Long,
                            onDone: (Map<String, Any?>) -> Unit) {
        val failed = { onDone(ChannelCodec.error(req.requestId, ChannelCodec.ANALYSIS_FAILED)) }
        try {
            // 화면에 상자를 그릴 사진 크기. 스크린샷은 회전 정보가 없고 트리 좌표와 크기가 같다.
            val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                .also { BitmapFactory.decodeFile(req.imagePath, it) }
            if (size.outWidth <= 0 || size.outHeight <= 0) {
                onDone(ChannelCodec.error(req.requestId, ChannelCodec.IMAGE_READ_FAILED)); return
            }
            val tRead = SystemClock.elapsedRealtime() - t0
            val maps = screensForApp(tree, req.packageName, req.screens)
            val pick = pickScreenWithTree(tree, elements, maps)
            val wanted = if (req.selector == null && req.targetViewId == null && req.targetDesc == null) null
                         else TreeTarget(req.selector, req.targetViewId, req.targetDesc)
            val target = wanted?.let { findTargetInTree(tree.nodes, it) }
            val hint = if (wanted != null && target == null) hiddenHint(tree.nodes, wanted) else null
            // 트리 경로의 LLM 판정 근거: 앵커 1개 이상, 또는 창 제목이 맞음(서명 2점 이상)
            val evidence = { m: GuidanceMap -> matchedAnchors(elements, m.screenAnchors) >= 1 || treeScore(tree, m.tree) >= 2 }
            Log.i(tag, "tree ${tRead}ms, lines=${elements.size}, basis=${pick.basis}, maps=${maps.size}, hint=${hint != null}")
            judgeThenFinish(req, elements, maps, pick, target, hint, evidence, size.outWidth, size.outHeight, tRead, t0, onDone, failed)
        } catch (e: Exception) { failed() }
    }

    // ---------- 사진 경로 (기존) ----------
    private fun analyzePhoto(req: AnalyzeRequest, t0: Long, onDone: (Map<String, Any?>) -> Unit) {
        val image = try { InputImage.fromFilePath(context, Uri.fromFile(File(req.imagePath))) }
                    catch (e: Exception) { onDone(ChannelCodec.error(req.requestId, ChannelCodec.IMAGE_READ_FAILED)); return }

        val failed = { onDone(ChannelCodec.error(req.requestId, ChannelCodec.ANALYSIS_FAILED)) }
        recognizer.process(image)
            .addOnSuccessListener { text -> try {
                val tOcr = SystemClock.elapsedRealtime() - t0
                val lines = text.textBlocks.flatMap { it.lines }.map { l ->
                    OcrLine(l.text, l.boundingBox?.let { Box(it.left, it.top, it.right, it.bottom) }) }
                val elements = toUiElements(lines)
                val pick = pickScreenByAnchors(elements, req.screens)
                val target = req.selector?.let { findTarget(elements, it) }

                // 로그에는 줄 수와 시간만 남긴다. 인식한 글자·가린 값·상자 좌표는 찍지 않는다 (K10, 협업규격_최종 3.3)
                Log.i(tag, "ocr ${tOcr}ms, lines=${elements.size}")
                val (uprightWidth, uprightHeight) = uprightSize(image.width, image.height, image.rotationDegrees)
                Log.i(tag, "rotation ${image.rotationDegrees}°, size ${uprightWidth}x${uprightHeight}")
                judgeThenFinish(req, elements, req.screens, pick, target, null,
                    { m: GuidanceMap -> matchedAnchors(elements, m.screenAnchors) >= 1 },
                    uprightWidth, uprightHeight, tOcr, t0, onDone, failed)
            } catch (e: Exception) { failed() } }
            .addOnFailureListener { failed() }   // 명세서 6.2 예외 동작
    }

    // ---------- 두 경로 공통: (필요하면) LLM 판단기 → 개인정보 → 응답 ----------
    private fun judgeThenFinish(req: AnalyzeRequest, elements: List<UiElement>, maps: List<GuidanceMap>,
                                pick: ScreenPick, target: TargetMatch?, hint: String?,
                                evidence: (GuidanceMap) -> Boolean,
                                width: Int, height: Int, tFirst: Long, t0: Long,
                                onDone: (Map<String, Any?>) -> Unit, failed: () -> Unit) {
        val screen = pick.screen
        val needs = judge != null && needsJudge(pick.basis, req.selector, target)
        if (!needs) return finish(req, elements, screen, target, hint, width, height, tFirst, t0, onDone, failed)
        // 판단기는 기다리는 일이라 뒤 스레드에서 돌리고, 결과는 메인 스레드로 돌려 이어 간다.
        judgeThread.execute {
            val r = try { applyJudge(elements, maps, req.selector, screen, target, judge, pick.basis, evidence) }
                    catch (e: Exception) { JudgedResult(screen, target, false) }
            if (r.usedJudge) Log.i(tag, "judge used, basis=${pick.basis}, screen=${r.screen != null}, " +
                "overruled=${r.overruled}, target=${r.target != null}")
            // 판단기가 대상을 찾았으면 숨은 구역 안내는 필요 없다
            val h = if (r.target != null) null else hint
            main.post { finish(req, elements, r.screen, r.target, h, width, height, tFirst, t0, onDone, failed) }
        }
    }

    // ---------- 개인정보 → 응답 ----------
    private fun finish(req: AnalyzeRequest, elements: List<UiElement>, screen: GuidanceMap?, target: TargetMatch?,
                       hint: String?, width: Int, height: Int, tFirst: Long, t0: Long,
                       onDone: (Map<String, Any?>) -> Unit, failed: () -> Unit) {
        runEntityExtraction(joinLabels(elements)) { mlkit, mlkitOk -> try {
            val pii = piiHits(elements, mlkit)
            val total = SystemClock.elapsedRealtime() - t0
            Log.i(tag, "total ${total}ms")
            onDone(ChannelCodec.encode(AnalyzeResult(
                requestId = req.requestId, width = width, height = height,
                screenId = screen?.screenId,
                elements = elements,
                target = target,
                pii = pii, regexOk = true, mlkitOk = mlkitOk,
                ocrMs = tFirst, totalMs = total,
                hint = hint,
            )))
        } catch (e: Exception) { failed() } }
    }

    // ML Kit 개체 추출 (N1). 모델이 내려받아져 있는지 먼저 확인한다.
    // - 없으면 내려받기만 뒤에서 시작하고(한 번만) 이번 분석은 기다리지 않고 정규식만 쓴다 → mlkit: failed
    // - 있으면 추출하되 ANNOTATE_LIMIT_MS 안에 끝나지 않으면 failed
    // done(후보, ok 여부): ok가 아니면(모델 없음·확인 실패·시간 초과·추출 실패) 모두 failed (K9)
    private fun runEntityExtraction(text: String, done: (List<Candidate>, Boolean) -> Unit) {
        var finished = false
        fun finish(c: List<Candidate>, ok: Boolean) { if (!finished) { finished = true; done(c, ok) } }

        modelManager.isModelDownloaded(entityModel)
            .addOnSuccessListener { downloaded ->
                if (downloaded != true) { startModelDownload(); finish(emptyList(), false); return@addOnSuccessListener }
                main.postDelayed({ finish(emptyList(), false) }, ANNOTATE_LIMIT_MS)
                val params = EntityExtractionParams.Builder(text)
                    .setEntityTypesFilter(setOf(Entity.TYPE_PHONE, Entity.TYPE_EMAIL, Entity.TYPE_ADDRESS,
                        Entity.TYPE_PAYMENT_CARD, Entity.TYPE_URL))
                    .build()
                extractor.annotate(params)
                    .addOnSuccessListener { list ->
                        finish(list.flatMap { a -> a.entities.mapNotNull { e ->
                            typeName(e.type)?.let { Candidate(a.start, a.end, it) } } }, true)
                    }
                    .addOnFailureListener { finish(emptyList(), false) }
            }
            .addOnFailureListener { finish(emptyList(), false) }
    }

    // 다음 분석부터 쓰도록 뒤에서 내려받는다. 결과를 기다리지 않는다. 실패하면 다음 분석 때 다시 시도한다.
    private fun startModelDownload() {
        if (!downloading.compareAndSet(false, true)) return
        extractor.downloadModelIfNeeded()
            .addOnCompleteListener { t ->
                downloading.set(false)
                Log.i(tag, "entity model download ${if (t.isSuccessful) "done" else "failed"}")
            }
    }

    // R5: 엔진 이름을 붙이지 않는다. 9개 밖의 유형은 버린다.
    private fun typeName(t: Int): String? = when (t) {
        Entity.TYPE_PHONE -> "전화"; Entity.TYPE_EMAIL -> "이메일"
        Entity.TYPE_ADDRESS -> "주소"; Entity.TYPE_PAYMENT_CARD -> "카드"
        Entity.TYPE_URL -> "URL"; else -> null
    }
}
