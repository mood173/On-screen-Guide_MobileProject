// D1~D5 단계 화면 (협업규격 4.2 6번 6-3, 검토 결론 4-2 2번 표, 시스템설계 3-6).
// 흐름 규칙(다른 화면이면 분석 안 함 등)은 guide_flow_test "다른 화면의 단계"가 보고,
// 여기서는 화면이 흐름의 값(stepOnOtherScreen)대로 사진 / 안내 칸과 버튼 문구를 고르는지만 본다.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/app/app.dart';
import 'package:screen_guide/app/guide_flow.dart';
import 'package:screen_guide/features/capture/data/sample_images.dart';
import 'package:screen_guide/features/guide/ui/guide_step_screen.dart';
import 'package:screen_guide/shared/cells/screen_image.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';

import '../../app/two_screen_guidance.dart';
import '../../support/test_flow.dart';

void _phoneSize(WidgetTester tester, {Size logical = const Size(412, 892)}) {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = logical * 3;
  addTearDown(tester.view.reset);
}

/// 설정 사진으로 두 화면 기능을 시작 → 1단계(같은 화면). [toCard]면 다음 → 2단계(다른 화면, 카드).
/// 위젯 시험의 가짜 시계 안에서는 분석기의 Future가 끝나지 않으므로 tester.runAsync로 부른다.
Future<GuideFlow> _flowAt({required bool toCard}) async {
  final f = testFlow(guidance: const TwoScreenGuidance());
  await f.dispatch(ActionId.captureGallery);
  await f.dispatch(ActionId.capturePick, SampleImage.settings.id);
  await f.dispatch(ActionId.captureConfirm);
  await f.dispatch(ActionId.analyzeRun);
  await f.dispatch(ActionId.guideStart, twoScreenAction);
  if (toCard) await f.dispatch(ActionId.guideNext);
  return f;
}

void main() {
  testWidgets('다른 화면의 단계: 사진 대신 안내 칸, 보조 버튼은 "이 화면 올려서 짚어 보기"', (tester) async {
    _phoneSize(tester);
    final f = (await tester.runAsync(() => _flowAt(toCard: true)))!;
    expect(f.stepOnOtherScreen, isTrue);
    await tester.pumpWidget(ScreenGuideApp(flow: f));
    await tester.pumpAndSettle();

    expect(
      find.byType(ScreenImage),
      findsNothing,
      reason: '이미지 없이 (검토 결론 4-2)',
    );
    expect(find.text(GuideStepScreen.otherScreenTitle), findsOneWidget);
    expect(find.text('보내기를 눌러주세요'), findsOneWidget, reason: '할 일');
    expect(find.text('메시지가 보내져요.'), findsOneWidget, reason: '누르면 일어나는 일');
    expect(find.text(GuideStepScreen.uploadLabel), findsOneWidget);
    expect(find.text(GuideStepScreen.mismatchLabel), findsNothing);
  });

  testWidgets('같은 화면의 단계: 사진과 테두리, 안내 칸 없음, 보조 버튼은 "화면이 달라요"', (tester) async {
    _phoneSize(tester);
    final f = (await tester.runAsync(() => _flowAt(toCard: false)))!;
    expect(f.stepOnOtherScreen, isFalse);
    await tester.pumpWidget(ScreenGuideApp(flow: f));
    await tester.pumpAndSettle();

    expect(find.byType(ScreenImage), findsOneWidget);
    expect(find.text(GuideStepScreen.otherScreenTitle), findsNothing);
    expect(
      GuideStepScreen.mismatchLabel,
      '화면이 달라요 · 화면 올려서 짚어 보기',
      reason: '시스템설계 3-6의 이름. 누르면 다시 분석이 아니라 새 화면을 받는다 (검토 결론 4-2 3번, 6-4c)',
    );
    expect(find.text(GuideStepScreen.mismatchLabel), findsOneWidget);
    expect(find.text(GuideStepScreen.uploadLabel), findsNothing);
  });

  testWidgets('카드의 올리기 버튼: 관문대로 켜져 있고, 누르면 기능을 유지한 채 갤러리 목록으로 (6-4)', (
    tester,
  ) async {
    _phoneSize(tester);
    final f = (await tester.runAsync(() => _flowAt(toCard: true)))!;
    await tester.pumpWidget(ScreenGuideApp(flow: f));
    await tester.pumpAndSettle();

    final upload = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text(GuideStepScreen.uploadLabel),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    expect(upload.onPressed != null, f.allows(ActionId.guideMismatch));

    await tester.runAsync(() async {
      await tester.tap(find.text(GuideStepScreen.uploadLabel));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(f.screen, ScreenId.g, reason: '갤러리 세션이라 목록으로 (guideMismatch)');
    expect(f.uploading, isTrue);
    expect(f.action?.actionId, twoScreenAction.actionId, reason: '기능은 그대로');
    expect(f.step, 1);
  });

  testWidgets('카드에서 "안내 완료"를 누르면 완료 화면', (tester) async {
    _phoneSize(tester);
    final f = (await tester.runAsync(() => _flowAt(toCard: true)))!;
    await tester.pumpWidget(ScreenGuideApp(flow: f));
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(find.text('안내 완료')); // 2 / 2 단계라 주 버튼은 "안내 완료"
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(f.screen, ScreenId.done);
  });

  testWidgets('화면 읽기: 안내 칸은 한 덩어리로 읽힌다', (tester) async {
    _phoneSize(tester);
    final handle = tester.ensureSemantics();
    final f = (await tester.runAsync(() => _flowAt(toCard: true)))!;
    await tester.pumpWidget(ScreenGuideApp(flow: f));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
        '${GuideStepScreen.otherScreenTitle}. ${GuideStepScreen.otherScreenBody}',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  for (final scale in [1.5, 2.0]) {
    testWidgets('작은 화면 360×640, 글씨 $scale배: 같은 화면 단계(긴 보조 버튼 문구)가 넘치지 않는다', (
      tester,
    ) async {
      _phoneSize(tester, logical: const Size(360, 640));
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final f = (await tester.runAsync(() => _flowAt(toCard: false)))!;
      await tester.pumpWidget(ScreenGuideApp(flow: f));
      await tester.pumpAndSettle();
      expect(find.text(GuideStepScreen.mismatchLabel), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final scale in [1.5, 2.0]) {
    testWidgets('작은 화면 360×640, 글씨 $scale배: 카드 화면이 넘치지 않는다', (tester) async {
      _phoneSize(tester, logical: const Size(360, 640));
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final f = (await tester.runAsync(() => _flowAt(toCard: true)))!;
      await tester.pumpWidget(ScreenGuideApp(flow: f));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
