import 'package:screen_guide/app/guide_flow.dart';
import 'package:screen_guide/features/analyze/data/fake_analyzer.dart';
import 'package:screen_guide/features/analyze/data/channel_scan_service.dart';
import 'package:screen_guide/features/analyze/data/fake_scan_service.dart';
import 'package:screen_guide/features/analyze/data/method_channel_analyzer.dart';
import 'package:screen_guide/features/analyze/domain/scan_service.dart';
import 'package:screen_guide/features/analyze/domain/screen_analyzer.dart';
import 'package:screen_guide/features/capture/data/fake_input.dart';
import 'package:screen_guide/features/capture/data/file_input_cleanup.dart';
import 'package:screen_guide/features/capture/data/image_files.dart';
import 'package:screen_guide/features/capture/data/media_gallery_input.dart';
import 'package:screen_guide/features/capture/data/picker_camera_input.dart';
import 'package:screen_guide/features/capture/domain/image_input.dart';
import 'package:screen_guide/features/guidance_map/data/asset_guidance_repository.dart';
import 'package:screen_guide/features/guidance_map/data/downloaded_map_store.dart';
import 'package:screen_guide/features/guidance_map/data/remote_map_updater.dart';
import 'package:screen_guide/features/guidance_map/data/fake_map_updater.dart';
import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/features/guidance_map/domain/map_updater.dart';
import 'package:screen_guide/features/history/data/sqlite_history_repository.dart';
import 'package:screen_guide/features/history/domain/history.dart';
import 'package:screen_guide/features/share/data/share_plus_sharer.dart';
import 'package:screen_guide/features/share/domain/sharer.dart';

/// 실행 시 `--dart-define=FAKE_ANALYZER=false`를 주면 실제 Kotlin 분석기를 쓴다.
/// 기본값은 가짜 분석기: Kotlin 채널이 계약 v1 응답 형식으로 바뀌기 전까지 화면 작업은 가짜로 한다.
const bool useFakeAnalyzer = bool.fromEnvironment(
  'FAKE_ANALYZER',
  defaultValue: true,
);

/// 앱 전체의 연결 지점 묶음. (개발 계약 v1 결정 3: 외부 DI 패키지 없이 생성자 주입)
///
/// 구현 객체를 만드는 곳은 **이 파일뿐**이다 (협업규격_최종 2장). 진짜 구현을 만든 사람이
/// 그 포트의 공용 시험(test/ports/)을 통과시킨 뒤 [bootstrap]에서 **자기 줄만** 바꿔 끼운다.
///
/// | 포트 | 구현 담당 | 지금 | 진짜로 바꿀 때 |
/// |---|---|---|---|
/// | ScreenAnalyzer | 강민준 | FakeAnalyzer | MethodChannelAnalyzer (Kotlin 채널이 계약 v1 형식이 되면) |
/// | GuidanceRepository | 최정혁 | **AssetGuidanceRepository** — `FAKE_ANALYZER=false`면 설정 앱 실제 맵(`settings_v1.json`), 가짜 분석기면 체험용 맵(`sample_v1.json`) | — (실제 맵 탑재, 11/30) |
/// | HistoryRepository | 최정혁 | **SqliteHistoryRepository** (앱 전용 DB 폴더의 SQLite) | — (교체함, 11/21) |
/// | CameraInput | 최정혁 | **PickerCameraInput** (image_picker) | — (교체함, 11/12) |
/// | InputCleanup | 최정혁 | **FileInputCleanup** (앱 복사본·image_picker 잔여 정리, app_settings) | — (교체함, 11/13) |
/// | GalleryInput | 최정혁 | **MediaGalleryInput** (photo_manager) — `FAKE_ANALYZER=false`일 때만. 가짜 분석기 모드는 FakeGalleryInput(샘플) | 실제 분석기가 기본이 되면 항상 진짜 |
/// | Sharer | 최정혁 | **SharePlusSharer** (시스템 공유 시트, 텍스트만) | — (교체함, 11/21) |
/// | MapUpdater | 최정혁 | **RemoteMapUpdater** — `FAKE_ANALYZER=false`면 Firebase Firestore `feature_maps/latest`로 갱신(설정은 `--dart-define-from-file=firebase_config.json`), 가짜 분석기면 FakeMapUpdater | — (11/30) |
class AppDependencies {
  const AppDependencies({
    required this.analyzer,
    required this.guidance,
    required this.history,
    required this.galleryInput,
    required this.cameraInput,
    required this.inputCleanup,
    required this.sharer,
    required this.mapUpdater,
    required this.scanService,
  });

  final ScreenAnalyzer analyzer;
  final GuidanceRepository guidance;
  final HistoryRepository history;
  final GalleryInput galleryInput;
  final CameraInput cameraInput;
  final InputCleanup inputCleanup;
  final Sharer sharer;
  final MapUpdater mapUpdater;
  final ScanService scanService;

  GuideFlow createFlow() => GuideFlow(
    analyzer: analyzer,
    guidance: guidance,
    history: history,
    galleryInput: galleryInput,
    cameraInput: cameraInput,
    inputCleanup: inputCleanup,
    sharer: sharer,
    mapUpdater: mapUpdater,
    scanService: scanService,
  );

  /// 앱이 끝날 때 여는 자원을 닫는다 (E-10). 기록 DB만 닫을 것이 있고, 없으면 아무 일도 하지 않는다.
  Future<void> dispose() async {
    final h = history;
    if (h is SqliteHistoryRepository) await h.close();
  }
}

AppDependencies bootstrap({bool? fake}) {
  final useFake = fake ?? useFakeAnalyzer;
  final files = CacheImageFiles(); // 가짜 입력이 샘플을 앱 임시 폴더에 복사할 때 쓴다
  // 최정혁: 실제 분석기면 설정 앱 실제 맵 + Firebase에서 맵 갱신, 가짜 분석기면 체험용 맵 + 갱신 없음
  // (가짜 분석기의 샘플 정답은 체험용 화면 ID demo.* 기준이라 실제 맵으로는 체험 흐름이 돌지 않는다)
  final mapStore = DownloadedMapStore();
  final guidance = useFake
      ? AssetGuidanceRepository()
      : AssetGuidanceRepository(
          asset: AssetGuidanceRepository.settingsAsset,
          store: mapStore,
        );
  return AppDependencies(
    analyzer: useFake ? FakeAnalyzer() : MethodChannelAnalyzer(), // 강민준
    guidance: guidance, // 최정혁 (위)
    history: SqliteHistoryRepository(), // 최정혁: 기록 로컬 DB (sqflite)
    // 최정혁: 실제 분석기면 기기 사진 보관함, 가짜 분석기면 체험용 샘플 갤러리
    // (가짜 분석기는 샘플 파일 이름으로 정답을 찾으므로 기기 사진으로는 체험 흐름이 돌지 않는다)
    galleryInput: useFake
        ? FakeGalleryInput(files: files)
        : MediaGalleryInput(),
    cameraInput: PickerCameraInput(), // 최정혁: image_picker (기기 기본 카메라)
    inputCleanup: FileInputCleanup(), // 최정혁: 앱 복사본·image_picker 잔여 정리, 설정 열기
    sharer: SharePlusSharer(), // 최정혁: 시스템 공유 시트 (share_plus)
    mapUpdater: useFake
        ? FakeMapUpdater()
        : RemoteMapUpdater(guidance: guidance, store: mapStore), // 최정혁
    // 강민준: 접근성 ■ 수집 준비 — 실제 분석기면 Kotlin 서비스, 가짜 분석기면 항상 켜짐
    scanService: useFake ? FakeScanService() : ChannelScanService(),
  );
}
