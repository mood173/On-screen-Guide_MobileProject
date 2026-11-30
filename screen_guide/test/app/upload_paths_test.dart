// 4.2 6번 6-4d: 화면 올리기 — 전수 탐색 (검토 결론 4-2 3·5번, 시스템설계 3-6·10-1).
//
// 방법: flow_explorer.dart의 전수 탐색을 데모 맵·두 화면 맵으로 돌린다. 버튼을 누를 때마다 확인한다:
//   Ⓔ 사진이 없으면 분석 결과·테두리도 없다 ("결과는 그 사진의 것", 6-4a 점검에서 찾은 버그)
//   Ⓕ 올리는 중이면 고른 기능이 있다 (맞출 기능 없이 올리는 상태는 없다, 4-2 "기능은 유지한 채")
//   Ⓖ 단계 화면(D1~D5)에 서면 올리기는 꺼져 있다 (맞췄거나 취소했으면 끝)
//   Ⓗ 올리기가 아닌데 막 받은 사진(GR·CR, 결과 없음)이면 고른 기능이 없다
//      (기능을 유지하는 길은 "화면 올리기" 하나, 시스템설계 3-6, 6-4c)
// 버튼 한 번을 보고:
//   Ⓙ 목록(G)에서 뒤로 눌러 단계 화면으로 갔으면, 누르기 전 사진은 올리기를 시작한 사진 그대로였다
//      (새 사진은 맞추기를 거쳐야 단계로 간다 — 6-4a 재점검에서 찾은 버그. 상태 규칙 Ⓔ~Ⓗ로는 안 보였다)
// 그리고 Ⓘ 올린 사진을 분석해 단계로 맞춘 길이 있다 — 규칙만 있고 그 길을 한 번도 안 가지 않게.
//
// 상태 열쇠에 "올리는 중"과 "올리기를 시작한 사진 그대로인가"가 들어 있어야 올리기 길을 따로 펼친다
// (flow_explorer.dart key 주석). 늦은 응답·취소 같은 시간 문제는 guide_flow_test "올린 사진 맞추기"가 맡는다.

import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/app/stage.dart';
import 'package:screen_guide/features/capture/domain/image_input.dart';
import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';

import 'flow_explorer.dart';
import 'two_screen_guidance.dart';

/// 지금 흐름이 Ⓔ~Ⓗ를 어겼으면 그 까닭들 (Ⓙ는 버튼 한 번을 봐야 해서 [_explore]에서)
List<String> _broken(Run r) {
  final f = r.flow;
  final justReceived =
      (f.screen == ScreenId.gr || f.screen == ScreenId.cr) && f.result == null;
  return [
    if (f.picked == null && f.result != null) 'Ⓔ 사진이 없는데 분석 결과가 있음',
    if (f.picked == null && f.target != null) 'Ⓔ 사진이 없는데 테두리가 있음',
    if (f.uploading && f.action == null) 'Ⓕ 올리는 중인데 고른 기능이 없음',
    if (f.uploading && f.screen.stage == Stage.guide)
      'Ⓖ 단계 화면(${f.screen.name})인데 올리는 중',
    if (!f.uploading && justReceived && f.action != null)
      'Ⓗ 올리기가 아닌데 막 받은 사진(${f.screen.name})에 앞 기능(${f.action!.actionId})이 남음',
  ];
}

/// 탐색 한 번의 결과: 어긴 규칙과, 그 조건이 올리기 길을 실제로 갔는지 센 값
class _Seen {
  final bad = <String>[];

  /// Ⓘ 올리는 중에 분석을 눌러 단계 화면으로 간 횟수 (올린 사진을 단계에 맞춤)
  var matched = 0;

  /// 올리는 중에 오류 화면(E)·권한 안내(DENY)에 닿은 횟수 — 복구 길을 실제로 봤나
  var errorWhileUploading = 0;
  var denyWhileUploading = 0;
}

Future<(ExploreReport, _Seen)> _explore({
  GuidanceRepository? guidance,
  PickStatus cameraStatus = PickStatus.ok,
  PickStatus? galleryAccessThen,
  PickStatus? galleryUseThen,
  PickStatus? cameraThen,
}) async {
  final seen = _Seen();
  final report = await explore(
    guidance: guidance,
    cameraStatus: cameraStatus,
    galleryAccessThen: galleryAccessThen,
    galleryUseThen: galleryUseThen,
    cameraThen: cameraThen,
    onStep: (s) {
      final f = s.run.flow;
      for (final why in _broken(s.run)) {
        seen.bad.add('$why\n    길: ${showPath(s.path)}');
      }
      if (s.screenBefore == ScreenId.g &&
          s.pressed == ActionId.navBack &&
          f.screen.stage == Stage.guide &&
          !s.uploadNotReceivedBefore) {
        seen.bad.add(
          'Ⓙ 새 사진을 받은 목록에서 뒤로 → 맞추기 없이 단계(${f.screen.name})\n'
          '    길: ${showPath(s.path)}',
        );
      }
      if (s.uploadingBefore &&
          s.pressed == ActionId.analyzeRun &&
          f.screen.stage == Stage.guide) {
        seen.matched++;
      }
      if (f.uploading && f.screen == ScreenId.e) seen.errorWhileUploading++;
      if (f.uploading && f.screen == ScreenId.deny) seen.denyWhileUploading++;
    },
  );
  return (report, seen);
}

/// 같은 까닭이 여러 길에서 나오면 처음 몇 개만 보여 준다
List<String> _first(List<String> bad) => bad.take(10).toList();

void main() {
  const timeout = Timeout(Duration(minutes: 3));
  const two = TwoScreenGuidance();

  test('데모 맵 기본: Ⓔ~Ⓙ, 올려서 맞춘 길이 있다 (Ⓘ)', () async {
    final (_, s) = await _explore();
    expect(_first(s.bad), isEmpty);
    expect(s.matched, greaterThan(0), reason: 'Ⓘ');
  }, timeout: timeout);

  test('두 화면 맵 기본: Ⓔ~Ⓙ, Ⓘ', () async {
    final (r, s) = await _explore(guidance: two);
    expect(_first(s.bad), isEmpty);
    expect(s.matched, greaterThan(0), reason: 'Ⓘ');
    expect(r.visited, contains(ScreenId.d2));
  }, timeout: timeout);

  // 아래 셋은 "첫 사진은 받고, 올릴 때 실패"하는 조건이다 (6-4d 점검: 늘 실패하는 조건으로는
  // 안내를 시작조차 못 해 올리는 중 E·DENY에 한 번도 안 갔다). 그 길에 실제로 닿았는지도 센다.

  // 6-4a 점검에서 찾은 버그(올리다 "사용" 실패 → E → 갤러리 → 뒤로 → 사진 없는 단계)가 이 길이다
  test('두 화면 맵, 갤러리 "사용"이 두 번째부터 실패: Ⓔ~Ⓙ, 올리는 중 E에 닿는다', () async {
    final (_, s) = await _explore(
      guidance: two,
      galleryUseThen: PickStatus.readFailed,
    );
    expect(_first(s.bad), isEmpty);
    expect(s.errorWhileUploading, greaterThan(0), reason: '올리는 중 E 길을 실제로 봤다');
  }, timeout: timeout);

  test('두 화면 맵, 갤러리 권한이 두 번째부터 거부: Ⓔ~Ⓙ, 올리는 중 DENY에 닿는다', () async {
    final (_, s) = await _explore(
      guidance: two,
      galleryAccessThen: PickStatus.permissionDenied,
    );
    expect(_first(s.bad), isEmpty);
    expect(
      s.denyWhileUploading,
      greaterThan(0),
      reason: '올리는 중 DENY 길을 실제로 봤다',
    );
  }, timeout: timeout);

  test('두 화면 맵, 카메라가 두 번째부터 읽기 실패: Ⓔ~Ⓙ, 올리는 중 E에 닿는다', () async {
    final (_, s) = await _explore(
      guidance: two,
      cameraThen: PickStatus.readFailed,
    );
    expect(_first(s.bad), isEmpty);
    expect(s.errorWhileUploading, greaterThan(0), reason: '카메라 세션 올리는 중 E');
  }, timeout: timeout);

  test('두 화면 맵, 카메라 늘 읽기 실패: Ⓔ~Ⓙ, 갤러리로 올려서 맞춘 길 (Ⓘ)', () async {
    final (_, s) = await _explore(
      guidance: two,
      cameraStatus: PickStatus.readFailed,
    );
    expect(_first(s.bad), isEmpty);
    expect(s.matched, greaterThan(0));
  }, timeout: timeout);
}
