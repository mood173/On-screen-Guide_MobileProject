// RG · RC 결과 화면의 "이 기능의 화면이 아니에요" (협업규격 4.2 6번 6-4b, 검토 결론 4-2 ③).
// 흐름 규칙(맞추기·올리기 켜고 끄기)은 guide_flow_test "올린 사진 맞추기"가 보고,
// 여기서는 화면이 흐름의 값(notThisFeature)대로 안내 칸과 [다시 올리기]를 고르는지만 본다.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/app/app.dart';
import 'package:screen_guide/app/guide_flow.dart';
import 'package:screen_guide/features/capture/data/sample_images.dart';
import 'package:screen_guide/features/guidance_map/data/demo_guidance.dart';
import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/features/guide/ui/result_screen.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';

import '../../support/test_flow.dart';

void _phoneSize(WidgetTester tester, {Size logical = const Size(412, 892)}) {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = logical * 3;
  addTearDown(tester.view.reset);
}

/// 채팅 사진으로 채팅 기능을 시작하고, [upload]면 설정 화면을 올려 ③(이 기능의 화면이 아님)까지.
/// 아니면 평소 결과 화면. 가짜 시계 안에서는 분석기의 Future가 끝나지 않으므로 tester.runAsync로 부른다.
Future<GuideFlow> _flowAt({
  required bool upload,
  GuidanceRepository? guidance,
}) async {
  final f = testFlow(guidance: guidance);
  Future<void> pick(SampleImage s) async {
    await f.dispatch(ActionId.capturePick, s.id);
    await f.dispatch(ActionId.captureConfirm);
    await f.dispatch(ActionId.analyzeRun);
  }

  await f.dispatch(ActionId.captureGallery);
  await pick(SampleImage.chat);
  if (!upload) return f;
  await f.dispatch(ActionId.guideStart, f.availableActions.first);
  await f.dispatch(ActionId.guideMismatch);
  await pick(SampleImage.settings);
  return f;
}

/// 설정 화면에서 시작하는 기능이 없는 맵 (화면은 알아보지만 기능 0개 — 두 화면 기능의 둘째 화면 같은 경우)
class _NoSettingsActions extends DemoGuidanceRepository {
  const _NoSettingsActions();
  @override
  Future<List<GuideAction>> actionsFor(String screenId) async =>
      screenId == 'demo.settings' ? const [] : super.actionsFor(screenId);
}

void main() {
  testWidgets('③: 안내 칸과 [다시 올리기], 기능 목록은 그대로 ([기능 다시 고르기])', (tester) async {
    _phoneSize(tester);
    final f = (await tester.runAsync(() => _flowAt(upload: true)))!;
    expect(f.notThisFeature, isTrue);
    await tester.pumpWidget(ScreenGuideApp(flow: f));
    await tester.pumpAndSettle();

    expect(find.text(ResultScreen.notThisTitle), findsOneWidget);
    expect(find.text(ResultScreen.notThisBody), findsOneWidget);
    expect(find.text(ResultScreen.reuploadLabel), findsOneWidget);
    for (final a in f.availableActions) {
      expect(find.byKey(ValueKey('action-${a.actionId}')), findsOneWidget);
    }
  });

  testWidgets('③인데 올린 화면의 기능이 0개: 설명은 "다른 화면을 다시 올려 주세요."', (tester) async {
    _phoneSize(tester);
    final f = (await tester.runAsync(
      () => _flowAt(upload: true, guidance: const _NoSettingsActions()),
    ))!;
    expect(f.notThisFeature, isTrue);
    expect(f.availableActions, isEmpty);
    await tester.pumpWidget(ScreenGuideApp(flow: f));
    await tester.pumpAndSettle();

    expect(find.text(ResultScreen.notThisTitle), findsOneWidget);
    expect(find.text(ResultScreen.notThisBodyNoActions), findsOneWidget);
    expect(
      find.text(ResultScreen.notThisBody),
      findsNothing,
      reason: '고를 기능이 없으니 "골라 주세요"라고 하지 않는다',
    );
    expect(find.text(ResultScreen.reuploadLabel), findsOneWidget);
  });

  testWidgets('평소 결과 화면: 안내 칸·[다시 올리기] 없음 (Figma RG 그대로)', (tester) async {
    _phoneSize(tester);
    final f = (await tester.runAsync(() => _flowAt(upload: false)))!;
    expect(f.notThisFeature, isFalse);
    await tester.pumpWidget(ScreenGuideApp(flow: f));
    await tester.pumpAndSettle();

    expect(find.text(ResultScreen.notThisTitle), findsNothing);
    expect(find.text(ResultScreen.reuploadLabel), findsNothing);
  });

  testWidgets('[다시 올리기]를 누르면 같은 기능을 유지한 채 목록(G)으로', (tester) async {
    _phoneSize(tester);
    final f = (await tester.runAsync(() => _flowAt(upload: true)))!;
    final actionId = f.action?.actionId;
    await tester.pumpWidget(ScreenGuideApp(flow: f));
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(find.text(ResultScreen.reuploadLabel));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(f.screen, ScreenId.g);
    expect(f.uploading, isTrue);
    expect(f.action?.actionId, actionId);
  });

  testWidgets('화면 읽기: 안내 칸은 한 덩어리로 읽힌다', (tester) async {
    _phoneSize(tester);
    final handle = tester.ensureSemantics();
    final f = (await tester.runAsync(() => _flowAt(upload: true)))!;
    await tester.pumpWidget(ScreenGuideApp(flow: f));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
        '${ResultScreen.notThisTitle}. ${ResultScreen.notThisBody}',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  for (final scale in [1.5, 2.0]) {
    testWidgets('작은 화면 360×640, 글씨 $scale배: ③ 화면이 넘치지 않는다', (tester) async {
      _phoneSize(tester, logical: const Size(360, 640));
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final f = (await tester.runAsync(() => _flowAt(upload: true)))!;
      await tester.pumpWidget(ScreenGuideApp(flow: f));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
