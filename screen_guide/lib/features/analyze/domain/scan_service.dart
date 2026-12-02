/// 포트: 접근성 ■ 수집 준비 (강민준).
///
/// 홈의 "화면 실시간 스캔"이 쓴다. 상시 읽기는 하지 않는다 — 사용자가 ■를 누를 때만 찍는다.
///
/// 구현체
/// - ChannelScanService: Kotlin 접근성 서비스 (채널 screen_guide/analyze의 captureServiceOn · openAccessibilitySettings)
/// - FakeScanService: 시험 · 가짜 분석기 모드. 켜짐 여부를 정해 두고 설정을 연 횟수만 센다.
abstract interface class ScanService {
  /// 화면길잡이 접근성 서비스가 켜져 있는지. 확인할 수 없으면 false.
  Future<bool> isOn();

  /// 기기의 접근성 설정 화면을 연다. 켜는 것은 사용자가 직접 한다.
  Future<void> openSettings();
}
