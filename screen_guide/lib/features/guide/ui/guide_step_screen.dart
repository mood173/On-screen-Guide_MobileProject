import 'package:flutter/material.dart';

import 'package:screen_guide/app/guide_flow.dart';
import 'package:screen_guide/shared/cells/guide_scaffold.dart';
import 'package:screen_guide/shared/cells/screen_image.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/theme/app_tokens.dart';

/// D1~D5 · 단계별 안내 (Figma 15:233 ~ 15:257)
///
/// 위쪽 진행 막대(n/N), 목표 UI 인디고 테두리, 안내 카드(#EFEEFF), "다음 단계" / "화면이 달라요 · 화면 올려서 짚어 보기".
/// 단계가 바뀌면 카드가 옆으로 넘어간다 (설계 6.2: 흐름은 애니메이션을 기다리지 않음).
///
/// 다른 화면의 단계(`flow.stepOnOtherScreen`)는 사진 대신 "다른 화면" 안내 칸을 그리고,
/// 보조 버튼을 "이 화면 올려서 짚어 보기"로 보인다 — 같은 `guideMismatch` (검토 결론 4-2, 6-3).
/// Figma에는 이 모양이 없다(13장 X9). D 프레임 배치·색 토큰은 그대로, 사진 칸만 바꾼다 (docs/figma.md 9번).
class GuideStepScreen extends StatelessWidget {
  const GuideStepScreen({super.key, required this.flow});
  final GuideFlow flow;

  /// 다른 화면 안내 칸 문구 (시험이 같은 값을 본다)
  static const otherScreenTitle = '이 단계는 다른 화면에서 해요';
  static const otherScreenBody = '휴대폰에서 아래 안내를 따라 해 주세요. 막히면 그 화면을 올려 주세요.';

  /// 보조 버튼 문구: 같은 화면 / 다른 화면. 둘 다 같은 `guideMismatch`(새 화면을 받아 맞추기, 검토 결론 4-2 3번).
  /// 같은 화면 쪽은 시스템설계 3-6의 이름 — Figma·기능 개념 정리의 "다시 분석"은 4-2 전 동작이라 바꿈 (figma.md 9번, 6-4c).
  static const mismatchLabel = '화면이 달라요 · 화면 올려서 짚어 보기';
  static const uploadLabel = '이 화면 올려서 짚어 보기';

  @override
  Widget build(BuildContext context) {
    final s = flow.currentStep!;
    final other = flow.stepOnOtherScreen;
    final n = flow.step + 1, total = flow.totalSteps;
    VoidCallback? on(ActionId id) =>
        flow.allows(id) ? () => flow.dispatch(id) : null;
    return GuideScaffold(
      title: '단계별 안내 · $n / $total',
      onBack: () => flow.dispatch(ActionId.navBack),
      body: [
        _Progress(value: n / total),
        Text(flow.action!.title, style: AppText.title),
        if (other) const _OtherScreenNotice() else _Photo(flow: flow),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          transitionBuilder: (child, a) => SlideTransition(
            position: Tween(
              begin: const Offset(0.15, 0),
              end: Offset.zero,
            ).animate(a),
            child: FadeTransition(opacity: a, child: child),
          ),
          child: Container(
            key: ValueKey(flow.step),
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpace.instructionPad),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.instruction, style: AppText.instructionTitle),
                const SizedBox(height: 6),
                Text(
                  flow.locating ? '화면에서 위치를 확인하고 있어요…' : s.result,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.instructionSub,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      footer: [
        PrimaryAction(
          n == total ? '안내 완료' : '다음 단계',
          onPressed: on(ActionId.guideNext),
        ),
        SecondaryAction(
          other ? uploadLabel : mismatchLabel,
          onPressed: on(ActionId.guideMismatch),
        ),
      ],
    );
  }
}

/// 같은 화면의 단계: 사진 위에 목표 테두리, 찾는 중이면 빙글이.
class _Photo extends StatelessWidget {
  const _Photo({required this.flow});
  final GuideFlow flow;

  @override
  Widget build(BuildContext context) {
    final img = flow.picked!;
    final r = flow.result!;
    return Stack(
      children: [
        ScreenImage(
          path: img.path!,
          imageWidth: r.imageWidth,
          imageHeight: r.imageHeight,
          target: flow.target?.box,
          dimOthers: true,
          height: 350,
        ),
        if (flow.locating)
          const Positioned.fill(
            child: Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          ),
      ],
    );
  }
}

/// 다른 화면의 단계: 사진 없이 "다른 화면에서 해요" 안내 칸. 화면 읽기는 한 덩어리로 읽는다.
/// 흰 카드(CP·DENY의 안내 카드와 같은 모양)로 그린다 — 회색은 보조 버튼 색이라 누르는 것처럼 보였다 (11/28 에뮬레이터 확인).
class _OtherScreenNotice extends StatelessWidget {
  const _OtherScreenNotice();

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label:
        '${GuideStepScreen.otherScreenTitle}. ${GuideStepScreen.otherScreenBody}',
    child: ExcludeSemantics(
      child: SizedBox(
        width: double.infinity,
        child: WhiteCard(
          padding: const EdgeInsets.all(AppSpace.cardPadLarge),
          child: const Column(
            children: [
              Icon(
                Icons.phone_android_rounded,
                size: 40,
                color: AppColors.textTertiary,
              ),
              SizedBox(height: 10),
              Text(
                GuideStepScreen.otherScreenTitle,
                textAlign: TextAlign.center,
                style: AppText.listTitle,
              ),
              SizedBox(height: 6),
              Text(
                GuideStepScreen.otherScreenBody,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.cardBody,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Progress extends StatelessWidget {
  const _Progress({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: value),
      duration: const Duration(milliseconds: 300),
      builder: (context, v, _) => LinearProgressIndicator(
        value: v,
        minHeight: AppSpace.progressHeight,
        color: AppColors.primary,
        backgroundColor: AppColors.divider,
      ),
    ),
  );
}
