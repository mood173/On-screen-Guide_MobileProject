package com.screenguide.screen_guide

import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// 보고서 4.8 방식 B: Flutter는 경로와 맵 조각만 넘기고, 분석은 Kotlin 모듈에서 끝낸다.
// 실패도 result.error가 아니라 result.success(오류 응답 본문)로 알린다 (협업규격_최종 3.3).
//
// 접근성 수집(■)용 — 모두 같은 채널:
//   Kotlin → Flutter  captureSaved        ■로 찍어 갤러리에 저장한 뒤 이 화면이 열림 → Flutter가 "갤러리에서 선택"으로
//   Flutter → Kotlin  takePendingCapture  앱이 새로 켜지며 열린 경우(Flutter가 아직 없었음) 한 번 true
//                     captureServiceOn    접근성 서비스가 켜져 있는지
//                     openAccessibilitySettings  접근성 설정 화면 열기 (사용자가 직접 켜야 한다)
//                     clearCaptures       저장해 둔 트리 모두 지우기
class MainActivity : FlutterActivity() {
    private lateinit var analyzer: Analyzer
    private var channel: MethodChannel? = null
    @Volatile private var pendingCapture = false

    override fun onCreate(savedInstanceState: Bundle?) {
        pendingCapture = intent?.getBooleanExtra(GuideAccessibilityService.EXTRA_OPEN_GALLERY, false) == true
        super.onCreate(savedInstanceState)
        // 앱을 켤 때 오래된 트리 정리 (방금 ■로 찍은 것은 30분 안이라 남는다)
        try { GuideAccessibilityService.pruneCaptures(GuideAccessibilityService.captureDir(cacheDir)) } catch (e: Exception) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 기기 안 LLM 판단기: 모델 파일(files/llm/model.litertlm)이 없으면 아무것도 하지 않고 규칙만 쓴다
        analyzer = Analyzer(applicationContext, LiteRtLmJudge(applicationContext))
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "screen_guide/analyze").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "analyze" -> {
                        val req = ChannelCodec.decode(call.arguments)
                        if (req == null) {
                            result.success(ChannelCodec.error(ChannelCodec.requestIdOf(call.arguments), ChannelCodec.NO_PATH))
                        } else {
                            analyzer.analyze(req) { result.success(it) }
                        }
                    }
                    "takePendingCapture" -> { result.success(pendingCapture); pendingCapture = false }
                    "captureServiceOn" -> result.success(GuideAccessibilityService.running)
                    "openAccessibilitySettings" -> {
                        startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(null)
                    }
                    "clearCaptures" -> {
                        GuideAccessibilityService.captureDir(cacheDir).deleteRecursively()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // 앱이 이미 떠 있을 때 ■로 찍은 경우: Flutter에 바로 알린다
        if (intent.getBooleanExtra(GuideAccessibilityService.EXTRA_OPEN_GALLERY, false)) {
            channel?.invokeMethod("captureSaved", null) ?: run { pendingCapture = true }
        }
    }
}
