// 협업규격 3.4 호출 시점 표 (지형주가 지킨다) — 4.2 7번. 표의 다섯 줄을 이 파일에 순서대로 모은다.
//
// | 무엇                          | 언제                                   | 시험                                  |
// |-------------------------------|----------------------------------------|---------------------------------------|
// | InputCleanup.clearLeftovers   | 앱 시작                                | 이 파일 1                             |
// | InputCleanup.release          | 세션이 끝날 때                         | copy_paths_test.dart (7-2), guide_flow_test "오류 뒤 떠남" (7-1) |
// | HistoryRepository.save        | 마무리(안내 완료)에서만                | 이 파일 3 (어디서·몇 번·한 안내에 한 번), guide_flow_test "같은 안내를 두 번 저장" (#9 E-6) |
// | Sharer.shareText              | 공유 전 확인을 거친 뒤에만, 마무리·기록 | share_paths_test.dart (5번)           |
// | MapUpdater.checkForUpdate     | 앱 시작. 결과를 기다리지 않는다        | 이 파일 2                             |
//
// 같은 3.4의 결과 표 "MapUpdateStatus.offline / rejected → 아무것도 막지 않는다"도 이 파일 2에서 본다.
// 시작 때 "버튼 등록부 검사"(시스템설계 3-2)는 시험이 아니라 컴파일러가 한다 (handle의 switch에 default 없음).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/app/guide_flow.dart';
import 'package:screen_guide/features/capture/data/sample_images.dart';
import 'package:screen_guide/features/capture/domain/image_input.dart';
import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/features/guidance_map/domain/map_updater.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';

import '../support/test_flow.dart';
import 'flow_explorer.dart';
import 'two_screen_guidance.dart';

/// 부른 횟수를 세는 정리. [never]면 청소가 끝나지 않는다 (기다리면 멈추는지 보려고).
class _CountingCleanup implements InputCleanup {
  _CountingCleanup({this.never = false});
  final bool never;
  var cleared = 0;
  @override
  Future<void> clearLeftovers() {
    cleared++;
    return never ? Completer<void>().future : Future.value();
  }

  @override
  Future<void> openAppSettings() async {}
  @override
  Future<void> release(PickedImage image) async {}
}

/// 부른 횟수를 세는 맵 갱신. [result]가 null이면 끝나지 않는다.
class _CountingUpdater implements MapUpdater {
  _CountingUpdater([this.result]);
  final MapUpdateResult? result;
  var calls = 0;
  @override
  Future<MapUpdateResult> checkForUpdate() {
    calls++;
    final r = result;
    return r == null ? Completer<MapUpdateResult>().future : Future.value(r);
  }
}

/// 홈에서 설정 샘플로 안내를 끝까지 (한 단계 기능) → DONE
Future<void> _guideToDone(GuideFlow f) async {
  await f.dispatch(ActionId.captureGallery);
  await f.dispatch(ActionId.capturePick, SampleImage.settings.id);
  await f.dispatch(ActionId.captureConfirm);
  await f.dispatch(ActionId.analyzeRun);
  await f.dispatch(ActionId.guideStart, f.availableActions.first);
  for (var i = 0; i < 5 && f.screen != ScreenId.done; i++) {
    await f.dispatch(ActionId.guideNext);
  }
}

void main() {
  group('1. clearLeftovers: 앱 시작', () {
    test('start()가 남은 복사본 청소를 한 번 부른다', () async {
      final cleanup = _CountingCleanup();
      testFlow(cleanup: cleanup).start();
      await Future<void>.delayed(Duration.zero);
      expect(cleanup.cleared, 1);
    });

    test('청소가 끝나지 않아도 기다리지 않는다: 홈에서 바로 갤러리를 연다', () async {
      final cleanup = _CountingCleanup(never: true);
      final f = testFlow(cleanup: cleanup)..start();
      await f.dispatch(ActionId.captureGallery);
      expect(f.screen, ScreenId.g);
    });
  });

  group('2. checkForUpdate: 앱 시작, 결과를 기다리지 않는다', () {
    test('start()가 맵 갱신 확인을 한 번 부른다', () async {
      final updater = _CountingUpdater(
        const MapUpdateResult(MapUpdateStatus.upToDate, 'r1'),
      );
      testFlow(mapUpdater: updater).start();
      await Future<void>.delayed(Duration.zero);
      expect(updater.calls, 1);
    });

    test('갱신이 끝나지 않아도 안내를 끝까지 한다', () async {
      final f = testFlow(mapUpdater: _CountingUpdater())..start();
      await _guideToDone(f);
      expect(f.screen, ScreenId.done);
    });

    for (final status in [MapUpdateStatus.offline, MapUpdateStatus.rejected]) {
      test('갱신 결과가 ${status.name}여도 아무것도 막지 않는다 (3.4 결과 표)', () async {
        final f = testFlow(
          mapUpdater: _CountingUpdater(MapUpdateResult(status, 'r0')),
        )..start();
        await Future<void>.delayed(Duration.zero);
        await _guideToDone(f);
        expect(f.screen, ScreenId.done);
        expect(f.notice, isNull, reason: '갱신 실패를 사용자에게 알리지 않는다');
      });
    }
  });

  group('3. save: 마무리(안내 완료)에서만', () {
    /// 모든 상태를 돌며, 저장이 **불릴 때마다** "DONE에서 저장 버튼 한 번"이었는지,
    /// 그리고 이번 안내(홈을 떠난 뒤)에서 처음 저장인지 본다.
    /// 기록 수가 아니라 호출 수로 센다 — 같은 id 덮어쓰기도 잡으려고 (CountingHistory 주석).
    Future<(int, List<String>)> savesAt({
      PickStatus galleryUse = PickStatus.ok,
      PickStatus cameraStatus = PickStatus.ok,
      GuidanceRepository? guidance,
    }) async {
      var saves = 0;
      final bad = <String>[];
      await explore(
        galleryUse: galleryUse,
        cameraStatus: cameraStatus,
        guidance: guidance,
        onStep: (s) {
          if (s.savesNow == 0) return;
          saves++;
          if (s.screenBefore != ScreenId.done ||
              s.pressed != ActionId.historySave ||
              s.savesNow > 1) {
            bad.add(
              '${s.screenBefore.name}에서 ${s.pressed.name}로 저장 ${s.savesNow}번\n'
              '    길: ${showPath(s.path)}',
            );
          }
          // 한 안내에 저장은 한 번 (#9 E-6, 11/23 팀 결정 "같은 안내는 1건만").
          // 11/22 5번 세션이 찾은 길: DONE → 저장 → 공유하기 → P → 뒤로 → DONE → 또 저장
          if (s.savesThisSessionBefore > 0) {
            bad.add(
              '이번 안내에서 이미 저장했는데 또 저장\n'
              '    길: ${showPath(s.path)}',
            );
          }
        },
      );
      return (saves, bad);
    }

    const timeout = Timeout(Duration(minutes: 3));

    test('기본: 저장은 DONE의 "안내 기록에 저장"에서만', () async {
      final (saves, bad) = await savesAt();
      expect(bad, isEmpty);
      expect(saves, greaterThan(0), reason: '탐색이 실제로 저장까지 가 봤다');
    }, timeout: timeout);

    test('갤러리·카메라 읽기 실패를 거쳐도 저장은 DONE에서만', () async {
      for (final (g, c) in [
        (PickStatus.readFailed, PickStatus.ok),
        (PickStatus.ok, PickStatus.readFailed),
      ]) {
        final (saves, bad) = await savesAt(galleryUse: g, cameraStatus: c);
        expect(bad, isEmpty);
        expect(saves, greaterThan(0));
      }
    }, timeout: timeout);

    test('두 화면 맵: 카드 단계를 거친 기능도 저장은 DONE에서만, 한 안내에 한 번 (6-5)', () async {
      final (saves, bad) = await savesAt(guidance: const TwoScreenGuidance());
      expect(bad, isEmpty);
      expect(saves, greaterThan(0));
    }, timeout: timeout);
  });

  // 4. release → copy_paths_test.dart, 5. shareText → share_paths_test.dart (위 표)
}
