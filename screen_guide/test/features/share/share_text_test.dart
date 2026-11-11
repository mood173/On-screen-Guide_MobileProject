import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/features/analyze/data/sample_answers.dart';
import 'package:screen_guide/features/guidance_map/data/demo_guidance.dart';
import 'package:screen_guide/features/share/domain/share_text.dart';

// 공유 텍스트 (분석AI_제작범위 4-2): 인식 요소의 글자와 가린 값이 결과 문자열에 없다.
void main() {
  test('모양: 제목 한 줄, 단계마다 번호 한 줄, 빈 문구는 건너뜀', () {
    expect(
      buildShareText(' 글자 크기 바꾸기 ', ['디스플레이 및 터치를 눌러 주세요', ' ', '글꼴 크기를 바꿔 주세요']),
      '[화면길잡이] 글자 크기 바꾸기\n1. 디스플레이 및 터치를 눌러 주세요\n2. 글꼴 크기를 바꿔 주세요',
    );
    expect(buildShareText('제목', const []), '[화면길잡이] 제목');
  });

  test('개인정보가 보이는 화면을 분석한 세션이라도, 인식 글자와 가린 값이 공유 텍스트에 없다', () {
    // 세션: 대화 화면 샘플의 분석 결과 (인식 요소 13줄, 개인정보 후보 5건)
    const session = SampleAnswer.chat;
    final action = DemoGuidance.actions.firstWhere((a) => a.actionId == 'chat.send');

    // 흐름이 공유할 때 넘길 수 있는 것은 기능 제목과 단계 문구뿐이다 (함수 인자에 분석 결과가 없다)
    final text = buildShareText(
      action.title,
      action.steps.map((s) => s.instruction).toList(),
    );

    // 단계 선택자('메시지 입력', '보내기')는 맵에 사람이 써 둔 글이라 단계 문구에 들어갈 수 있다. 그 둘을 뺀
    // 나머지 인식 줄(대화 내용, 번호, 이메일 등)은 하나도 들어 있으면 안 된다.
    // 한 글자 줄('요')은 보통 문장에도 들어 있어 포함 여부로 가릴 수 없으므로 뺀다.
    final selectors = action.steps.map((s) => s.selector).toSet();
    final recognized = session.elements
        .map((e) => e.label)
        .where((l) => !selectors.contains(l) && l.length >= 2);
    expect(recognized, isNotEmpty);
    for (final label in recognized) {
      expect(text.contains(label), isFalse, reason: '인식 줄 "$label"');
    }
    expect(session.pii, isNotEmpty);
    for (final p in session.pii) {
      expect(text.contains(p.masked), isFalse, reason: '가린 값 ${p.masked}');
    }
    // 원문 번호의 일부도 없다
    for (final raw in ['010-1234-5678', '02-123-4567', '110-123-456789', '900101', 'gildong']) {
      expect(text.contains(raw), isFalse, reason: raw);
    }
  });
}
