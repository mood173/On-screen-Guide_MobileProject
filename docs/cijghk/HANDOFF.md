# cijghk 인수인계

## 담당 범위

데이터·입출력 (협업규격_최종 4.3): `CameraInput`, `GalleryInput`, `InputCleanup`, 기능 맵 스키마·저장소, `HistoryRepository`, `Sharer`, (선택) `MapUpdater`, CI.
구현 계획은 `데이터_입출력_설계.md`, 작업별 기록은 `ai_log/`에 있다.

## 변경·검증 기록

### 2026-11-12~13 · `CameraInput` (브랜치 `feat/camera-input`)

- 변경: `screen_guide/lib/features/capture/data/picker_camera_input.dart`, `app_copy_files.dart`(새 파일), `lib/app/bootstrap.dart`(카메라 줄), `pubspec.yaml`(`image_picker` 추가), 시험 3개 파일.
- 검증: `flutter analyze` 0건, `flutter test` 91건 통과(Windows). Android 36 **에뮬레이터**에서 촬영 `ok`·복사본 해제·취소 `cancelled`·권한 거부 `permissionDenied` 확인. 실기기 확인은 하지 않았다.
- 권한 거부는 매니페스트에 `CAMERA`를 임시로 넣은 빌드로 확인했다(소스에는 넣지 않음).
- 남은 확인·요청: `ai_log/2026-11-12_camera-input.md` 5장 (매니페스트 `CAMERA` 선언과 `kotlin.incremental=false`는 강민준에게 요청, 취소 때 남는 0바이트 파일은 `InputCleanup`에서 처리, 카메라 화면 연결은 지형주).

### 2026-11-13 · `InputCleanup` (같은 브랜치 `feat/camera-input`)

- 변경: `screen_guide/lib/features/capture/data/file_input_cleanup.dart`(새 파일), `lib/app/bootstrap.dart`(정리 줄), `pubspec.yaml`(`app_settings` 추가), 시험 2개 파일.
- 검증: `flutter analyze` 0건, `flutter test` 102건 통과(Windows). Android 36 **에뮬레이터**에서 카메라 취소 때 남은 0바이트 파일·`sg_` 복사본이 `clearLeftovers`로 지워지고, `openAppSettings`로 앱 정보 화면이 열리는 것을 확인. 실기기 확인은 하지 않았다.
- 남은 것: `ai_log/2026-11-13_input-cleanup.md` 5장.

### 2026-11-13 · 기능 맵 스키마 v1 + `AssetGuidanceRepository` (같은 브랜치)

- 변경: `assets/feature_maps/schema_v1.json`·`sample_v1.json`(지금은 체험용 맵과 같은 내용), `lib/features/guidance_map/data/feature_map.dart`·`asset_guidance_repository.dart`, `bootstrap.dart`(guidance 줄), `pubspec.yaml`(에셋), 시험 2개 파일.
- 검증: 맵 시험 34건(단위 28, 공용 6). 에뮬레이터에서 앱 번들의 맵을 읽음(revision·화면·기능 확인).
- 남은 것: `ai_log/2026-11-13_feature-map.md` 5장 (실제 앱 맵 내용은 11/27 강민준).

### 2026-11-13 · `GalleryInput` (같은 브랜치)

- 변경: `lib/features/capture/data/media_gallery_input.dart`(새 파일), `app_copy_files.dart`(`saveBytes`), `bootstrap.dart`(갤러리 줄, 실제 분석기 모드에서만 진짜), `pubspec.yaml`(`photo_manager`), 시험 3개 파일.
- 검증: `flutter analyze` 0건, `flutter test` 149건 통과. Android 36 **에뮬레이터**에서 권한 허용·목록 4장·스크린샷 배지·한 장 고르기·해제·권한 거부 확인 (매니페스트 권한은 임시로 넣고 되돌림). 실기기 확인은 하지 않았다.
- 남은 것: `ai_log/2026-11-13_gallery-input.md` 5장 (매니페스트 `READ_MEDIA_IMAGES` 선언은 강민준 요청).

### 2026-11-16 · PR #3 합쳐짐, 매니페스트 권한 선언

- PR #3·#4·#5가 main에 합쳐진 상태에서 `flutter analyze` 0건, `flutter test` 181건 통과, 에뮬레이터에서 앱 실행 확인.
- `screen_guide/android/app/src/main/AndroidManifest.xml`에 `CAMERA`, `READ_MEDIA_IMAGES`, `READ_MEDIA_VISUAL_USER_SELECTED` 선언 — 사용자 지시로 main에 직접 push (`23d9a80`). `android/`는 강민준 담당이라 팀에 알릴 것.

### 2026-11-21 · `HistoryRepository`·`Sharer` (로컬 브랜치 `feat/history-db`, 커밋 전)

- 변경: `lib/features/history/data/sqlite_history_repository.dart`, `lib/features/share/data/share_plus_sharer.dart`(새 파일), `bootstrap.dart`(history·sharer 두 줄), `pubspec.yaml`(`sqflite`, `path`, `share_plus`, dev `sqflite_common_ffi`), 시험 4개 파일.
- 검증: `flutter analyze` 0건, `flutter test` 199건 통과(Windows). Android 36 **에뮬레이터**에서 기록 저장·재시작 후 유지·삭제, 공유 시트 열림·닫음(`dismissed`)·앱 선택 확인. 실기기 확인은 하지 않았다.
- 남은 것: `ai_log/2026-11-21_history-db.md`, `2026-11-21_sharer.md` 5장.

### 2026-11-30 · 실제 앱 맵 탑재, MapUpdater(Firebase), CI (로컬 브랜치 `feat/real-map`)

- 변경: `assets/feature_maps/settings_v1.json`(강민준 설정 앱 맵을 JSON으로), `guidance_map/data/`(`downloaded_map_store`, `map_release`, `firestore_map_release_source`, `remote_map_updater`, `asset_guidance_repository` 수정), `bootstrap.dart`(guidance·mapUpdater 줄), `pubspec.yaml`(`path_provider`, `crypto`, `firebase_core`, `cloud_firestore`), `firebase_release/`, `.github/workflows/ci.yml`, `screen_guide/.gitignore`, 시험 3개 파일.
- 검증: `flutter analyze` 0건, `flutter test` 432건 통과. Firestore 문서를 REST로 확인(유형·해시·보안 규칙). Android 36 **에뮬레이터** 실제 모드: 앱 시작 때 Firestore에서 맵을 받아 저장, 실제 설정 앱 캡처에서 화면 인식·대상 찾기, 비행기 모드 재시작, 앱 업데이트 흉내(더 새 판 선택). 실기기·CI 실제 실행은 미확인.
- 남은 것: `ai_log/2026-11-30_real-map-firebase-ci.md` 5장.
