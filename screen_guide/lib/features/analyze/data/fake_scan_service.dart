import 'package:screen_guide/features/analyze/domain/scan_service.dart';

/// 가짜 [ScanService] (시험 · 가짜 분석기 모드). 켜짐 여부를 정해 두고, 설정을 연 횟수만 센다.
class FakeScanService implements ScanService {
  FakeScanService({this.on = true});

  bool on;
  int settingsOpened = 0;

  @override
  Future<bool> isOn() async => on;

  @override
  Future<void> openSettings() async => settingsOpened++;
}
