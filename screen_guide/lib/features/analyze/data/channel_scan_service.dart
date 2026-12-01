import 'package:flutter/services.dart';

import 'package:screen_guide/features/analyze/data/method_channel_analyzer.dart';
import 'package:screen_guide/features/analyze/domain/scan_service.dart';

/// [ScanService]의 실제 구현: 분석과 같은 채널로 Kotlin(MainActivity)에 묻는다 (강민준).
/// 채널이 없거나 오류면 "꺼짐"·"아무것도 안 함"으로 처리한다 — 흐름이 멈추지 않게.
class ChannelScanService implements ScanService {
  ChannelScanService({MethodChannel? channel})
    : _channel =
          channel ?? const MethodChannel(MethodChannelAnalyzer.channelName);

  final MethodChannel _channel;

  @override
  Future<bool> isOn() async {
    try {
      return await _channel.invokeMethod<bool>('captureServiceOn') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<void>('openAccessibilitySettings');
    } on MissingPluginException {
      // 채널 없음
    } on PlatformException {
      // 채널 오류
    }
  }
}
