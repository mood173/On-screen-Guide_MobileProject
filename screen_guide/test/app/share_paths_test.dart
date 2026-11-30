// 협업규격 4.2 5번 "확인 화면 없이 공유되는 길 0개", 검토 결론 5장 필수, 역할설계 11/23~29 "공유 경로 전수 시험".
//
// 방법: flow_explorer.dart의 전수 탐색. 홈에서 갈 수 있는 상태를 모두 찾아가며 열린 버튼을 다 누르고,
// 거기에 더해 열려 있든 아니든 "보내기"(shareSend)를 직접 한 번 눌러 본다.
//
// 지키는 규칙: 공유가 한 번 일어날 때마다, 그 버튼 순서에서 마지막 "공유하기"(sharePrepare) 뒤에
// "확인했어요"(shareConfirm)가 있어야 한다. 즉 P에서 확인하지 않고 보내진 길이 하나도 없어야 한다.

import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/features/capture/domain/image_input.dart';
import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/contracts/error_code.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';

import 'flow_explorer.dart';
import 'two_screen_guidance.dart';

/// 탐색 한 번의 결과
class _Report {
  _Report(this.explored);
  final ExploreReport explored;
  var sends = 0;

  /// 기록 화면에서 들어가 보낸 횟수 (두 들어오는 곳을 모두 가 봤는지)
  var sendsFromHistory = 0;
  final badPaths = <List<Press>>[];
}

/// 이 버튼 순서로 보낸 것이 규칙에 맞는가: 마지막 공유하기 뒤에 확인했어요가 있어야 한다.
bool _confirmedBeforeSend(List<Press> path) {
  final lastPrepare = path.lastIndexWhere((p) => p.$1 == ActionId.sharePrepare);
  if (lastPrepare < 0) return false;
  return path.skip(lastPrepare + 1).any((p) => p.$1 == ActionId.shareConfirm);
}

/// 한 가지 조건에서 모든 상태를 찾아가며 공유 규칙을 확인한다.
Future<_Report> _explore({
  PickStatus galleryAccess = PickStatus.ok,
  PickStatus cameraStatus = PickStatus.ok,
  ErrorCode? analyzeFails,
  GuidanceRepository? guidance,
}) async {
  final sends = <List<Press>>[];
  final explored = await explore(
    galleryAccess: galleryAccess,
    cameraStatus: cameraStatus,
    analyzeFails: analyzeFails,
    guidance: guidance,
    alsoPress: {ActionId.shareSend}, // 열려 있지 않아도 "보내기"를 직접 눌러 본다 (관문이 막는지)
    onStep: (s) {
      // "이 한 번"에 보내졌는지만 센다 (앞에서 정상으로 보낸 기록은 세지 않는다)
      if (s.run.sharer.sent.length > s.sentBefore) sends.add(s.path);
    },
  );
  final r = _Report(explored);
  for (final path in sends) {
    r.sends++;
    final last = path.lastIndexWhere((p) => p.$1 == ActionId.sharePrepare);
    if (last > 0 && path[last - 1].$1 == ActionId.historyOpen) {
      r.sendsFromHistory++;
    }
    if (!_confirmedBeforeSend(path)) r.badPaths.add(path);
  }
  return r;
}

void main() {
  test('기본 (권한 허용): 확인 화면 없이 공유되는 길 0개', () async {
    final r = await _explore();
    expect(r.badPaths.map(showPath), isEmpty);
    // 탐색이 헛돌지 않았는지: 공유까지 실제로 가 봤고, 보낸 적이 있다
    expect(
      r.explored.visited,
      containsAll([
        ScreenId.d2, // 두 단계 기능(대화 샘플)까지
        ScreenId.done,
        ScreenId.history,
        ScreenId.p,
        ScreenId.share,
      ]),
    );
    expect(r.sends, greaterThan(0));
    expect(r.sendsFromHistory, greaterThan(0), reason: '기록에서 들어가 보낸 길도 가 봤다');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('권한 거부 (갤러리·카메라): 확인 화면 없이 공유되는 길 0개', () async {
    final r = await _explore(
      galleryAccess: PickStatus.permissionDenied,
      cameraStatus: PickStatus.permissionDenied,
    );
    expect(r.badPaths.map(showPath), isEmpty);
    expect(r.explored.visited, contains(ScreenId.deny));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('분석 실패: 확인 화면 없이 공유되는 길 0개 (오류 화면 E 포함)', () async {
    final r = await _explore(analyzeFails: ErrorCode.analysisFailed);
    expect(r.badPaths.map(showPath), isEmpty);
    expect(r.explored.visited, contains(ScreenId.e));
  }, timeout: const Timeout(Duration(minutes: 3)));

  // 4.2 6번 6-5: 다른 화면의 단계(카드)·화면 왕복 길도 지나가 본다
  test('두 화면 맵: 확인 화면 없이 공유되는 길 0개 (카드 단계를 거친 기능도)', () async {
    final r = await _explore(guidance: const TwoScreenGuidance());
    expect(r.badPaths.map(showPath), isEmpty);
    expect(
      r.explored.visited,
      containsAll([ScreenId.d2, ScreenId.done, ScreenId.share]),
    );
    expect(r.sends, greaterThan(0));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
