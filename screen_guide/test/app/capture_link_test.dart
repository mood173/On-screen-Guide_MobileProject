import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/app/capture_link.dart';
import 'package:screen_guide/app/stage.dart';
import 'package:screen_guide/features/capture/data/sample_images.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';

import '../support/test_flow.dart';

// ■(접근성 버튼)로 찍은 뒤 흐름으로 들어오는 입구 (강민준, 12/02).
void main() {
  test('홈에서 ■ → 갤러리에서 선택 화면', () async {
    final f = testFlow();
    await CaptureLink.openGallery(f);
    expect(f.screen, ScreenId.g);
  });

  test('단계 안내 중에 ■ → 세션을 이어 가며 새 화면을 올리는 갤러리로 (홈으로 끊지 않는다)', () async {
    final f = testFlow();
    await f.dispatch(ActionId.captureGallery);
    await f.dispatch(ActionId.capturePick, SampleImage.settings.id);
    await f.dispatch(ActionId.captureConfirm);
    await f.dispatch(ActionId.analyzeRun);
    final action = f.availableActions.first;
    await f.dispatch(ActionId.guideStart, action);
    expect(f.screen.stage, Stage.guide);

    await CaptureLink.openGallery(f);
    expect(f.screen, ScreenId.g);
    expect(f.action, same(action), reason: '고른 기능과 단계는 그대로');
  });
}
