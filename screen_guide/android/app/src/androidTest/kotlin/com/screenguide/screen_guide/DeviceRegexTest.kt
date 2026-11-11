package com.screenguide.screen_guide

import androidx.test.ext.junit.runners.AndroidJUnit4
import com.screenguide.screen_guide.logic.*
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

// N2: 정규식이 기기(ART, Android의 java.util.regex = ICU 기반)에서도 JVM JUnit과 같은 결과인지.
// 기대값은 src/test 의 RulesTest.r4_* 와 같다. 특히 한글·영문과 바로 붙은 번호("번호는900101-…")는
// \b 를 쓰던 때 엔진마다 결과가 달랐던 경우다.
@RunWith(AndroidJUnit4::class)
class DeviceRegexTest {
    private fun kinds(text: String) = merge(regexCandidates(text), text)
        .joinToString("; ") { text.substring(it.start, it.end) + "=" + it.type }.ifEmpty { "없음" }

    private val cases = listOf(
        // 한글·영문과 붙은 번호 (N2의 핵심)
        "번호는900101-1234567" to "900101-1234567=주민·외국인등록번호",
        "ID900101-1234567" to "900101-1234567=주민·외국인등록번호",
        "전화010-9876-5432번" to "010-9876-5432=휴대전화",
        "Tel.01098765432" to "01098765432=휴대전화",
        "abc010-1234-5678def" to "010-1234-5678=휴대전화",
        "대표번호0212345678" to "0212345678=유선전화",
        "계좌:3333-01-1234567" to "3333-01-1234567=계좌번호 추정",
        // 맞는 예
        "900101-1234567" to "900101-1234567=주민·외국인등록번호",
        "(900101-6234567)" to "900101-6234567=주민·외국인등록번호",
        "016-123-4567" to "016-123-4567=휴대전화",
        "031-123-4567" to "031-123-4567=유선전화",
        "070-1234-5678" to "070-1234-5678=유선전화",
        "전화 02-123-4567, 휴대 010-1234-5678" to "02-123-4567=유선전화; 010-1234-5678=휴대전화",
        "1002-345-678901" to "1002-345-678901=계좌번호 추정",
        "333-12-345678-9" to "333-12-345678-9=계좌번호 추정",
        // 틀린 예
        "900101-9234567" to "없음",
        "901301-1234567" to "없음",
        "1900101-1234567" to "없음",
        "900101-12345678" to "없음",
        "01012345" to "없음",
        "010123456789" to "없음",
        "1010-1234-5678" to "1010-1234-5678=계좌번호 추정",
        "071-1234-5678" to "071-1234-5678=계좌번호 추정",
        "1999-12-31" to "없음",
        "가격 12,000원" to "없음",
    )

    @Test fun 정규식_결과가_JVM_JUnit과_같다() {
        val wrong = cases.filter { (t, want) -> kinds(t) != want }.map { (t, want) -> "$t → ${kinds(t)} (기대 $want)" }
        assertEquals("기기에서 다른 결과: $wrong", 0, wrong.size)
    }

    @Test fun 요소에_붙은_번호의_elementIndex와_가린_값() {
        val e = listOf(UiElement("안내", Box(0, 0, 10, 10)), UiElement("번호는900101-1234567", Box(0, 20, 10, 30)))
        val p = piiHits(e).single()
        assertEquals(1, p.elementIndex)
        assertEquals("주민·외국인등록번호", p.type)
        assertEquals("900***-*****67", p.masked)
    }
}
