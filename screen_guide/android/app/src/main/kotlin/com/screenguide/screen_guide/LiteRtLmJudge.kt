package com.screenguide.screen_guide

import android.content.Context
import android.util.Log
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.SamplerConfig
import com.screenguide.screen_guide.logic.LlmJudge
import java.io.File
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

// 기기 안 LLM 판단기 (LiteRT-LM). 모델은 앱에 넣지 않고 files/llm/model.litertlm 에서 읽는다.
//
// 지키는 것
// - 모델 파일이 없거나, 아직 올리는 중이거나, 다른 판단이 진행 중이거나, 시간을 넘기면 null → 분석기는 규칙 결과 그대로.
// - 모델 올리기(최대 10초 걸릴 수 있음)는 앱이 켜질 때 뒤에서 한 번만 한다. 분석을 기다리게 하지 않는다.
// - CPU 백엔드: GPU는 기기마다 OpenCL 지원이 달라서, 어느 폰에서나 도는 쪽을 고른다.
// - 질문·답의 글자는 로그에 찍지 않는다 (K10). 걸린 시간과 성공 여부만.
// - judge()는 기다리는 함수라 메인 스레드에서 부르면 안 된다 (Analyzer가 뒤 스레드에서 부른다).
class LiteRtLmJudge(private val context: Context) : LlmJudge {
    private val tag = "ScreenGuide"
    private val worker = Executors.newSingleThreadExecutor()
    @Volatile private var engine: Engine? = null
    private val loading = AtomicBoolean(false)
    private val busy = AtomicBoolean(false)

    companion object {
        /** 판단 한 번을 기다리는 최대 시간. 넘기면 규칙 결과로 간다. 느린 기기에서 재 보고 조정한다. */
        const val TIMEOUT_MS = 5000L
        fun modelFile(context: Context) = File(context.filesDir, "llm/model.litertlm")
    }

    /** 모델이 있으면 뒤에서 한 번만 올린다. 여러 번 불러도 된다. */
    fun warmUp() {
        val file = modelFile(context)
        if (engine != null || !file.exists() || !loading.compareAndSet(false, true)) return
        worker.execute {
            val t0 = System.currentTimeMillis()
            try {
                val e = Engine(EngineConfig(modelPath = file.absolutePath, backend = Backend.CPU(), cacheDir = context.cacheDir.path))
                e.initialize()
                engine = e
                Log.i(tag, "llm ready ${System.currentTimeMillis() - t0}ms")
            } catch (t: Throwable) {
                Log.i(tag, "llm load failed ${t.javaClass.simpleName}")
            } finally {
                loading.set(false)
            }
        }
    }

    override fun judge(prompt: String): String? {
        val e = engine ?: run { warmUp(); return null }
        if (!busy.compareAndSet(false, true)) return null
        val t0 = System.currentTimeMillis()
        val task = worker.submit(Callable {
            // 매번 새 대화: 앞 판단이 다음 판단에 섞이지 않게. topK=1 → 늘 가장 그럴듯한 답 하나(재현 가능).
            e.createConversation(ConversationConfig(samplerConfig = SamplerConfig(topK = 1, topP = 1.0, temperature = 1.0)))
                .use { c -> c.sendMessage(prompt).toString() }
        })
        return try {
            task.get(TIMEOUT_MS, TimeUnit.MILLISECONDS).also { Log.i(tag, "llm judge ${System.currentTimeMillis() - t0}ms") }
        } catch (t: Throwable) {
            Log.i(tag, "llm judge failed ${t.javaClass.simpleName}")
            null
        } finally {
            busy.set(false)
        }
    }
}
