import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/features/guide/domain/align_step.dart';

// 단계 맞추기 (협업규격_최종 3.4): 시험 3경우 + 같은 화면의 단계가 연달아 있을 때
void main() {
  GuideStep step(String screenId) => GuideStep(
    screenId: screenId,
    selector: '선택',
    instruction: '눌러 주세요',
    result: '',
  );

  // 글자 크기 바꾸기와 같은 모양: 홈 → 디스플레이 → 글자 크기
  final steps = [
    step('settings.home'),
    step('settings.display'),
    step('settings.text_size'),
  ];

  test('① 다음 단계의 화면을 올리면 그 단계로 간다', () {
    expect(alignStep(steps, 0, 'settings.display'), 1);
    expect(alignStep(steps, 0, 'settings.text_size'), 2, reason: '건너뛴 경우도 앞쪽 첫 단계');
    expect(alignStep(steps, 1, 'settings.display'), 1, reason: '지금 단계 포함');
  });

  test('② 이전 화면으로 돌아가면 그 화면의 마지막 단계로 간다', () {
    expect(alignStep(steps, 2, 'settings.home'), 0);
    expect(alignStep(steps, 2, 'settings.display'), 1);
  });

  test('③ 이 기능에 없는 화면이면 null', () {
    expect(alignStep(steps, 1, 'settings.battery'), isNull);
    expect(alignStep(const [], 0, 'settings.home'), isNull);
  });

  test('같은 화면의 단계가 연달아 있으면 지금 단계에 머문다', () {
    final chat = [step('chat.room'), step('chat.room'), step('chat.done')];
    expect(alignStep(chat, 0, 'chat.room'), 0);
    expect(alignStep(chat, 1, 'chat.room'), 1, reason: '앞(0)으로 되돌아가지 않는다');
    // 뒤로 돌아간 경우: 이전 단계 중 마지막(1)
    expect(alignStep(chat, 2, 'chat.room'), 1);
  });

  test('current가 범위 밖이어도 예외 없이 가까운 끝에서 계산한다', () {
    expect(alignStep(steps, 9, 'settings.home'), 0);
    expect(alignStep(steps, -1, 'settings.text_size'), 2);
  });
}
