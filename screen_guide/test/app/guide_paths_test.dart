// 4.2 6번 6-5: 다른 화면의 단계 — 두 화면 맵으로 전수 탐색 (검토 결론 4-2 2번 표, 협업규격 3.4·4.2 6번).
//
// 방법: flow_explorer.dart의 전수 탐색을 시험용 두 화면 맵(two_screen_guidance.dart)으로 돌린다.
// 버튼을 누를 때마다, 단계 화면(D1~D5)에 있으면 확인한다:
//   Ⓐ 다른 화면의 단계면 테두리 없음 (카드에 옛 테두리가 남지 않는다)
//   Ⓑ 같은 화면의 단계면 테두리 있음 (찾았으면 테두리, 못 찾았으면 이미 E로 가 있어야 한다)
//   Ⓒ 단계 화면에 오류 값이 남아 있지 않음 (카드는 오류가 아니다)
// 그리고 Ⓓ 두 화면 기능으로 완료(DONE)까지 간 길이 있다 — "두 화면에 걸친 기능을 끝까지 진행".
//
// 탐색의 분석기는 지연이 0이라 버튼 처리가 끝나면 분석도 끝나 있다 → "찾는 중"인 상태가 없어 Ⓑ를 바로 본다.
// 늦은 응답 같은 시간 문제는 여기서 못 본다 → guide_flow_test "다른 화면의 단계"·"찾는 중 잠금"이 맡는다.

import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/app/stage.dart';
import 'package:screen_guide/features/capture/domain/image_input.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';

import 'flow_explorer.dart';
import 'two_screen_guidance.dart';

/// 지금 흐름이 Ⓐ~Ⓒ를 어겼으면 그 까닭들
List<String> _broken(Run r) {
  final f = r.flow;
  if (f.screen.stage != Stage.guide) return const [];
  return [
    if (f.stepOnOtherScreen && f.target != null)
      'Ⓐ 다른 화면 단계(${f.step + 1})인데 테두리가 있음',
    if (!f.stepOnOtherScreen && f.target == null)
      'Ⓑ 같은 화면 단계(${f.step + 1})인데 테두리가 없음',
    if (f.error != null) 'Ⓒ 단계 화면에 오류 값 ${f.error!.name}이 남아 있음',
  ];
}

Future<(ExploreReport, List<String>, int)> _explore({
  PickStatus galleryUse = PickStatus.ok,
  PickStatus cameraStatus = PickStatus.ok,
}) async {
  final bad = <String>[];
  var finishedTwoScreen = 0;
  final report = await explore(
    guidance: const TwoScreenGuidance(),
    galleryUse: galleryUse,
    cameraStatus: cameraStatus,
    onStep: (s) {
      for (final why in _broken(s.run)) {
        bad.add('$why\n    길: ${showPath(s.path)}');
      }
      final f = s.run.flow;
      if (f.screen == ScreenId.done &&
          f.action?.actionId == twoScreenAction.actionId) {
        finishedTwoScreen++;
      }
    },
  );
  return (report, bad, finishedTwoScreen);
}

void main() {
  const timeout = Timeout(Duration(minutes: 3));

  test('기본: 단계 화면 규칙 Ⓐ~Ⓒ, 두 화면 기능을 끝까지 (Ⓓ)', () async {
    final (r, bad, finished) = await _explore();
    expect(bad, isEmpty);
    expect(finished, greaterThan(0), reason: 'Ⓓ 두 화면 기능으로 완료까지 간 길');
    // D3(왕복 기능 3단계, 대상 없음)는 지연이 0이라 곧바로 E로 넘어가 머무는 상태로는 남지 않는다
    expect(r.visited, containsAll([ScreenId.d2, ScreenId.e, ScreenId.done]));
  }, timeout: timeout);

  // 읽기 실패로 E에 갔다가 다른 입력으로 바꿔 안내까지 가는 길 (Ⓒ: 오류 값이 남는지)
  test('갤러리 "사용" 읽기 실패를 거쳐도: 단계 화면 규칙', () async {
    final (_, bad, finished) = await _explore(
      galleryUse: PickStatus.readFailed,
    );
    expect(bad, isEmpty);
    expect(finished, greaterThan(0));
  }, timeout: timeout);

  test('카메라 읽기 실패를 거쳐도: 단계 화면 규칙', () async {
    final (_, bad, finished) = await _explore(
      cameraStatus: PickStatus.readFailed,
    );
    expect(bad, isEmpty);
    expect(finished, greaterThan(0));
  }, timeout: timeout);
}
