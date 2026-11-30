// 협업규격 4.2 7번 "홈으로 돌아온 뒤 복사본 0개", 3.4 호출 시점 `InputCleanup.release`,
// 시스템설계 6-4 6번·10-1, 검토 결론 4장 5번(이미지는 한 장, 제약 C01).
//
// 방법: flow_explorer.dart의 전수 탐색. 홈에서 갈 수 있는 상태를 모두 찾아가며 열린 버튼을 다 누르고,
// 누를 때마다 앱 복사본 장부(CopyLedger)를 본다.
//
// 지키는 규칙 (버튼 처리가 끝난 뒤마다):
//   ① 홈(H)이면 살아 있는 복사본 0개                — 4.2 7번 완료 기준
//   ② 살아 있는 복사본은 언제나 1개 이하            — 이미지는 한 장
//   ③ 살아 있는 복사본 = 흐름이 들고 있는 사진      — 양쪽을 본다
//      ③-가 살아 있는 것은 들고 있는 것뿐: 주인 없는 복사본이 없다 (세션이 끝나면 지운다, 3.4)
//      ③-나 들고 있는 것은 살아 있다: 쓰는 중에 지우지 않는다 (10-1 근거 "일찍 지우면 IMAGE_READ_FAILED")
//   ④ 오류 화면(E·DENY)에서 입력 버튼(갤러리·카메라·다시 고르기)을 누르면,
//      누르기 전에 흐름이 들고 있던 복사본을 그 버튼에서 지운다 — 시스템설계 10-1 "다시 고르는 순간 지운다"
// ③이 ①·②를 품지만, 실패했을 때 어느 규칙인지 바로 보이게 따로 적는다.
// ①~③만으로는 "늦게 지우기"를 못 잡는다: 7-1 전처럼 E → 갤러리 목록에서 흐름이 앞 사진을 계속 들고 있으면
// 주인 없는 복사본은 아니다(③ 통과). 그래서 ④를 따로 둔다 (11/27 틀려 보기에서 발견).
// 버튼 처리 **도중**은 보지 않는다: 카메라는 새 사진을 받은 뒤 앞 사진을 지워서(4장 5번 "받으면 지운다")
// 그 짧은 사이에는 두 장이 있다.
// 진짜 임시 폴더는 보지 않는다 (가짜 장부). 진짜 폴더는 에뮬레이터로 확인한다.

import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/app/stage.dart';
import 'package:screen_guide/features/capture/domain/image_input.dart';
import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/contracts/error_code.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';

import 'flow_explorer.dart';
import 'two_screen_guidance.dart';

/// 지금 흐름이 ①~③을 어겼으면 그 까닭들, 아니면 빈 목록
List<String> _broken(Run r) {
  final f = r.flow;
  final live = r.copies.live;
  final n = r.copies.count;
  final held = f.picked?.path;
  return [
    if (f.screen == ScreenId.h && n != 0) '① 홈인데 복사본 $n개 $live',
    if (n > 1) '② 복사본 $n개 $live',
    if (live.keys.any((p) => p != held) || (live[held] ?? 0) > 1)
      '③-가 흐름이 들고 있는 것은 $held, 살아 있는 것은 $live',
    if (held != null && (live[held] ?? 0) == 0) '③-나 흐름이 들고 있는 $held가 이미 지워짐',
  ];
}

/// 오류 화면에서 누르면 다시 고르는 것이 되는 버튼
const _inputButtons = {
  ActionId.captureGallery,
  ActionId.captureCamera,
  ActionId.captureRetake,
};

/// ④: 오류 화면에서 입력 버튼을 눌렀으면 앞 복사본을 그 버튼에서 지웠나
String? _leftAfterError(Step s) {
  final held = s.pickedBefore;
  if (held == null) return null; // 들고 있던 것이 없으면 지울 것도 없다
  if (s.screenBefore.stage != Stage.recover) return null;
  if (!_inputButtons.contains(s.pressed)) return null;
  if (s.releasedNow.contains(held)) return null;
  return '④ ${s.screenBefore.name}에서 ${s.pressed.name}을 눌렀는데 앞 복사본 $held을 지우지 않음';
}

/// 한 가지 조건에서 모든 상태를 찾아가며 규칙을 확인한다. 어긴 길을 모아 돌려준다.
Future<(ExploreReport, List<String>)> _explore({
  PickStatus galleryAccess = PickStatus.ok,
  PickStatus galleryUse = PickStatus.ok,
  PickStatus cameraStatus = PickStatus.ok,
  ErrorCode? analyzeFails,
  GuidanceRepository? guidance,
}) async {
  final bad = <String>[];
  final report = await explore(
    galleryAccess: galleryAccess,
    galleryUse: galleryUse,
    cameraStatus: cameraStatus,
    analyzeFails: analyzeFails,
    guidance: guidance,
    onStart: (r) => bad.addAll(_broken(r)),
    onStep: (s) {
      final reasons = _broken(s.run);
      final left = _leftAfterError(s);
      if (left != null) reasons.add(left);
      for (final why in reasons) {
        bad.add('$why\n    길: ${showPath(s.path)}');
      }
    },
  );
  return (report, bad);
}

void main() {
  const timeout = Timeout(Duration(minutes: 3));

  test('기본 (권한 허용): 홈이면 0개, 언제나 1개 이하, 주인 없는 복사본 없음', () async {
    final (r, bad) = await _explore();
    expect(bad, isEmpty);
    // 탐색이 헛돌지 않았는지: 갤러리·카메라 사진으로 안내 끝까지, 기록까지 가 봤다
    expect(
      r.visited,
      containsAll([
        ScreenId.gr,
        ScreenId.cr,
        ScreenId.d2,
        ScreenId.done,
        ScreenId.history,
        ScreenId.share,
      ]),
    );
  }, timeout: timeout);

  test('권한 거부 (갤러리·카메라): 복사본 규칙', () async {
    final (r, bad) = await _explore(
      galleryAccess: PickStatus.permissionDenied,
      cameraStatus: PickStatus.permissionDenied,
    );
    expect(bad, isEmpty);
    expect(r.visited, contains(ScreenId.deny));
  }, timeout: timeout);

  test('분석 실패: 복사본 규칙 (E → 갤러리·카메라·다시 고르기·홈)', () async {
    final (r, bad) = await _explore(analyzeFails: ErrorCode.analysisFailed);
    expect(bad, isEmpty);
    expect(r.visited, containsAll([ScreenId.e, ScreenId.cr]));
  }, timeout: timeout);

  // 아래 둘은 7-1(오류 뒤 떠남) 길을 전수 탐색으로도 지나가 본다.
  test('분석 실패 + 카메라 권한 거부: 복사본 규칙 (E → 카메라 → DENY → 갤러리)', () async {
    final (r, bad) = await _explore(
      analyzeFails: ErrorCode.analysisFailed,
      cameraStatus: PickStatus.permissionDenied,
    );
    expect(bad, isEmpty);
    expect(r.visited, containsAll([ScreenId.e, ScreenId.deny]));
  }, timeout: timeout);

  test('분석 실패 + 카메라 취소: 복사본 규칙 (E → 카메라 취소 → E)', () async {
    final (r, bad) = await _explore(
      analyzeFails: ErrorCode.analysisFailed,
      cameraStatus: PickStatus.cancelled,
    );
    expect(bad, isEmpty);
    expect(r.visited, contains(ScreenId.e));
  }, timeout: timeout);

  // 사진 읽기 실패(IMAGE_READ_FAILED)로 E에 가는 길. 다른 입력은 정상이라 E에서 바꿔 고르는 길도 지나간다.
  test('갤러리 "사용" 읽기 실패: 복사본 규칙 (GS → E, 카메라로 바꿔 안내 끝까지)', () async {
    final (r, bad) = await _explore(galleryUse: PickStatus.readFailed);
    expect(bad, isEmpty);
    expect(r.visited, containsAll([ScreenId.e, ScreenId.cr, ScreenId.done]));
  }, timeout: timeout);

  test('카메라 읽기 실패: 복사본 규칙 (CP → E, 갤러리로 바꿔 안내 끝까지)', () async {
    final (r, bad) = await _explore(cameraStatus: PickStatus.readFailed);
    expect(bad, isEmpty);
    expect(r.visited, containsAll([ScreenId.e, ScreenId.gr, ScreenId.done]));
  }, timeout: timeout);

  // 4.2 6번 6-5: 다른 화면의 단계(카드)·화면 왕복 길도 지나가 본다
  test('두 화면 맵: 복사본 규칙 (카드 단계를 거친 기능도)', () async {
    final (r, bad) = await _explore(guidance: const TwoScreenGuidance());
    expect(bad, isEmpty);
    expect(r.visited, containsAll([ScreenId.d2, ScreenId.done]));
  }, timeout: timeout);
}
