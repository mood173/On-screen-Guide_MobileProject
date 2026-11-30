import 'package:flutter/material.dart';

import 'package:screen_guide/app/guide_flow.dart';
import 'package:screen_guide/features/capture/domain/image_input.dart';
import 'package:screen_guide/features/guide/ui/recovery_table.dart';
import 'package:screen_guide/shared/cells/guide_scaffold.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/theme/app_tokens.dart';

/// E · 다시 시도 (Figma 15:281). 오류 코드만 보고 문구를 고른다. 추정 안내를 하지 않는다 (시스템설계_최종 3-9).
class ErrorScreen extends StatelessWidget {
  const ErrorScreen({super.key, required this.flow});
  final GuideFlow flow;

  @override
  Widget build(BuildContext context) {
    // 문구는 복구 표(recovery_table.dart)만 읽는다
    final (:title, :tip) = recoveryFor(flow.error);
    final camera = flow.input == InputKind.camera;
    VoidCallback? on(ActionId id) =>
        flow.allows(id) ? () => flow.dispatch(id) : null;
    return GuideScaffold(
      title: '다시 시도',
      onBack: () => flow.dispatch(ActionId.navBack),
      body: [
        const SizedBox(height: 24),
        Center(
          child: Container(
            width: 96,
            height: 96,
            decoration: const BoxDecoration(
              color: AppColors.privacySurface,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.refresh_rounded,
              size: 50,
              color: AppColors.caution,
            ),
          ),
        ),
        Text(
          camera ? '다시 촬영해 주세요' : '다시 골라 주세요',
          textAlign: TextAlign.center,
          style: AppText.headline.copyWith(fontSize: 25),
        ),
        Text(title, textAlign: TextAlign.center, style: AppText.listTitle),
        WhiteCard(
          child: Text(
            tip,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
              height: 1.5,
            ),
          ),
        ),
        Text(
          '오류 코드: ${flow.error?.wire ?? '-'}',
          textAlign: TextAlign.center,
          style: AppText.caption,
        ),
      ],
      // 세션의 입력 방식에 맞는 복구 버튼만 (기능별_검토_결론 8장). 실시간 다시 스캔은 오버레이가 붙을 때.
      footer: camera
          ? [
              PrimaryAction('다시 촬영', onPressed: on(ActionId.captureCamera)),
              SecondaryAction(
                '갤러리에서 고르기',
                onPressed: on(ActionId.captureGallery),
              ),
            ]
          : [
              PrimaryAction('다른 이미지 선택', onPressed: on(ActionId.captureRetake)),
              SecondaryAction('처음으로', onPressed: on(ActionId.navHome)),
            ],
    );
  }
}
