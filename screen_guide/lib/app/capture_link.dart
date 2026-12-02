import 'package:flutter/services.dart';

import 'package:screen_guide/app/guide_flow.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';

/// ■(접근성 버튼)로 찍은 화면을 기존 흐름에 잇는 입구 (강민준).
///
/// Kotlin 접근성 서비스가 ■ 순간의 스크린샷을 갤러리에 저장하고 화면길잡이를 연다.
/// 여기서는 그 신호를 받아 기존 "갤러리에서 선택"([ActionId.captureGallery])으로 보내기만 한다.
/// 방금 찍은 사진은 목록 맨 앞에 있고, 사용자가 고르면 기존 분석 길로 간다.
/// 분석기(Kotlin)가 사진 지문으로 ■ 때 저장한 앱 구조(트리)를 찾아 붙이므로, 흐름·계약은 바뀌지 않는다.
class CaptureLink {
  CaptureLink({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  /// 분석 채널과 같은 채널 (MethodChannelAnalyzer.channelName). 구현(data)을 import하지 않으려고 이름만 같이 둔다.
  static const channelName = 'screen_guide/analyze';

  final MethodChannel _channel;

  /// 신호를 기다린다. 앱이 ■ 때문에 새로 켜진 경우도 처리한다.
  /// 채널이 없거나(가짜 분석기·시험 환경) 오류면 아무것도 하지 않는다.
  Future<void> listen(GuideFlow flow) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'captureSaved') await openGallery(flow);
      return null;
    });
    try {
      final pending = await _channel.invokeMethod<bool>('takePendingCapture');
      if (pending == true) await openGallery(flow);
    } on MissingPluginException {
      // 채널 없음
    } on PlatformException {
      // 채널 오류
    }
  }

  /// 기존 "갤러리에서 선택" 화면으로.
  /// - 단계 안내 중이면 지금 단계를 이어 가며 새 화면을 올린다 (기존 "화면 올려서 짚어 보기" = guideMismatch).
  ///   따라 하다 모르겠으면 다음 화면에서 ■를 누르는 사용 방식이라, 세션을 끊으면 안 된다 (12/02 에뮬레이터 확인에서 발견:
  ///   단계 화면에서는 홈 이동이 관문에 막혀 ■를 눌러도 아무 일도 없었다).
  /// - 그 밖에는 다른 화면이면 먼저 홈으로 간다 (새 사진 = 새 세션).
  /// 모든 행동이 흐름의 관문(allowed)을 지나므로, 지금 허용되지 않는 화면이면 흐름이 무시한다.
  static Future<void> openGallery(GuideFlow flow) async {
    if (flow.allows(ActionId.guideMismatch)) {
      await flow.dispatch(ActionId.guideMismatch);
      return;
    }
    if (flow.screen != ScreenId.h) await flow.dispatch(ActionId.navHome);
    await flow.dispatch(ActionId.captureGallery);
  }
}
