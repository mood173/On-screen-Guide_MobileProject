# 실제 앱 맵 탑재 · MapUpdater(Firebase) · CI — 2026-11-30

브랜치: `feat/real-map` (로컬, 아직 올리지 않음) · 도구: Claude Code (Opus 5.5)
기준: `협업규격_최종` 3.2·4.3 #5·#8·#9, `기능_개념_정리` B01/B02·BE 5.2·6.2·6.3, `docs/cijghk/데이터_입출력_설계.md` 5장

## 1. 맡긴 일

1. **실제 앱 맵 탑재 (#5, 11/27)**: 11/30 main에 들어온 강민준의 설정 앱 맵(`settings_guidance.dart`, Dart 코드)을 앱이 실제로 쓰게 한다.
2. **MapUpdater (#8, 12/2)**: 사용자 결정으로 **Firebase**로 만든다. 처음엔 GitHub 저장소에서 받는 방식으로 만들다가 사용자가 Firebase로 바꿨다.
3. **CI (#9, 12/2)**: GitHub에서 `analyze`·`test`·JUnit 자동 실행.

## 2. 받은 구조

| 파일 | 하는 일 |
|---|---|
| `assets/feature_maps/settings_v1.json` | 설정 앱 실제 맵 (화면 5·기능 3). 강민준의 Dart 맵을 **임시 도구로 자동 변환**해 글자 그대로 옮김 |
| `guidance_map/data/asset_guidance_repository.dart` | `settingsAsset` 추가, `store`(내려받은 맵 먼저), `reload()` |
| `guidance_map/data/downloaded_map_store.dart` | 내려받은 맵을 앱 지원 폴더 `feature_map/downloaded.json`에 **원자적으로**(임시 파일 → 이름 바꾸기) 저장 |
| `guidance_map/data/map_release.dart` | 배포판 자료형 `MapRelease{schemaVersion, revision, sha256, mapText}`, 받는 곳 `MapReleaseSource` |
| `guidance_map/data/firestore_map_release_source.dart` | Firestore `feature_maps/latest` 문서를 **서버에서만** 읽음. 연결 값은 `--dart-define-from-file=firebase_config.json` (git에 안 올림) |
| `guidance_map/data/remote_map_updater.dart` | `RemoteMapUpdater`: 받기 → 같으면 upToDate → 해시 → 형식·규칙 → revision 일치 → 원자 저장 → reload |
| `firebase_release/latest.json`, `map_붙여넣기.txt` | Firestore에 올린 값 그대로 (콘솔 붙여넣기용) |
| `.github/workflows/ci.yml` | `flutter analyze`·`flutter test` + Kotlin JUnit |
| `lib/app/bootstrap.dart` | guidance·mapUpdater 줄: **실제 분석기 모드면 설정 앱 맵 + Firebase 갱신, 가짜 분석기면 체험용 맵 + 갱신 없음** |
| `pubspec.yaml` | `path_provider`, `crypto`, `firebase_core`, `cloud_firestore`, 에셋 `settings_v1.json` |
| `screen_guide/.gitignore` | `firebase_config.json`, `google-services.json` |
| 시험 | `settings_map_json_test`(JSON = Dart 맵), `remote_map_updater_test`(최신·갱신·오프라인·거부·문서 형식), `firebase_release_file_test`(올린 값이 검사 통과), 맵 공용 시험에 실제 맵 추가 |

## 3. 하나씩 물어본 것

| 물어본 것 | AI의 설명 |
|---|---|
| 실제 맵이 Dart로 왔는데 왜 JSON으로 옮겼나 | 앱은 JSON 맵을 읽고 규칙을 검사하는 구조이고, 맵 갱신(Firebase)도 JSON 글을 받아 같은 검사를 거친다. Dart로 두면 갱신을 할 수 없다. 옮긴 뒤 시험이 Dart 맵과 글자 단위로 같은지 확인한다 |
| 체험 모드에서는 왜 실제 맵을 안 쓰나 | 가짜 분석기의 샘플 정답이 체험용 화면 ID(`demo.*`) 기준이라 실제 맵으로는 체험 흐름이 멈춘다. 갤러리와 같은 방식으로 모드에 따라 고른다 |
| Firestore 문서는 어떤 모양인가 | `feature_maps/latest`: `schemaVersion`(int64), `revision`, `sha256`, `map`(맵 JSON 글). 보안 규칙은 이 컬렉션만 읽기 허용, 쓰기 금지 (BE 6.2) |
| API 키는 어디에 | 공개 저장소라 코드에 넣지 않고 `firebase_config.json`(git 제외)을 빌드 때 `--dart-define-from-file`로 넘긴다. 없으면 맵 갱신만 offline으로 넘어가고 앱은 앱에 든 맵으로 동작 |
| Android 쪽(`android/`, 강민준 담당)을 고쳤나 | 아니다. `google-services.json`·Gradle 플러그인 없이 Dart에서 `FirebaseOptions`로 연결한다. 인터넷 권한은 ML Kit 개체 추출 라이브러리가 이미 넣고 있어 release에도 있다 |
| 서명 검증은 | 하지 않는다(키 관리가 필요). 대신 쓰기가 막힌 Firestore 문서만 읽고, 해시·스키마·revision을 검사한다 |
| 배포된 문서가 없으면 | upToDate로 보고 앱에 든 맵을 계속 쓴다 (BE 6.3 "새 revision 없음 → 유지") |

## 4. 고친 것

- 처음엔 GitHub 저장소에서 받는 방식(`map_release/latest.json`)으로 만들었다가 사용자 결정으로 Firebase로 바꿈. 받는 부분만 `MapReleaseSource`로 떼어 검사·저장·실패 처리는 그대로 썼다.
- `dart format`이 강민준의 `settings_guidance.dart`·시험 파일 서식을 바꿔 → 되돌림(남의 파일).
- 시험 하나를 쓸데없이 복잡하게 쓴 것을 줄임.
- **점검에서 찾은 결함 (고침)**: ① 내려받은 맵을 무조건 먼저 써서, 앱을 업데이트해 앱 안 맵이 더 새것이 돼도 예전에 받은 맵이 쓰였다. ② 서버 판이 지금 판과 "다르기만" 하면 받아서, 더 오래된 판으로 덮어쓸 수 있었다. → revision 끝의 날짜(`YYYY-MM-DD[.n]`)로 새것을 판단하는 `FeatureMap.compareRevisions`를 두고, 저장소는 앱 맵·받은 맵 중 **더 새 판**을 쓰며(받은 것이 오래되면 지움), 갱신은 **더 새 판일 때만** 받는다. `schema_v1.json`에 revision 짓는 규칙을 적었다. 시험 6건 추가.
- 결과: `flutter analyze` 0건, `flutter test` 432건 통과 (Windows).

## 4-1. 확인

**Firestore (REST로 앱과 같은 방식으로 읽음, 11/30)**: `feature_maps/latest` 읽기 200, 필드 유형(int64·string) 맞음, `map` 해시 일치, 다른 컬렉션 읽기 403(보안 규칙 적용).

**Android 36 에뮬레이터, 실제 모드 + Firebase 설정 (11/30)**

| 확인 | 결과 |
|---|---|
| 앱 시작 | Firestore에서 맵을 받아 `files/feature_map/downloaded.json`(revision `settings-2026-11-30`) 저장. 오류·비정상 종료 0 |
| 실제 갤러리 → 설정 앱 캡처 home_1 → 실제 Kotlin 분석 | `settings.home` 인식, 기능 3개 표시, "글자 크기 바꾸기"·"앱 알림 켜고 끄기" 첫 단계 대상 찾음 (사용자 확인) |
| 같은 사진으로 "절전 모드 켜기" | NO_TARGET — `배터리`는 스크롤해야 보여 home_1에 없음. 강민준 문서에 적힌 대로 맞는 동작 |
| 설정 탭 "안내 자료 버전" | `settings-2026-11-30` (받은 맵을 씀) |
| **비행기 모드**로 앱을 다시 켬 | 비정상 종료 0, 설정 탭 그대로 `settings-2026-11-30` (받아 둔 맵 유지). 로그는 Firestore `UNAVAILABLE`뿐 → offline 처리 |
| **A** 결함 수정 빌드, 받은 판 11-30 > 앱 안 판 11-12 | 받은 판 11-30 사용 |
| **B** 앱 업데이트 흉내 (앱 안 판을 잠깐 12-15로 바꿔 빌드, 덮어 설치) | 앱 안 판 12-15 사용, 예전에 받은 11-30 파일 삭제, Firebase의 11-30(더 오래됨)은 받지 않음. 빌드 뒤 파일은 원래대로 되돌림 |
| **C** 원래 빌드(앱 안 11-12)로 되돌림 | Firebase에서 11-30을 다시 받아 사용 |
| 처음 시도의 NO_TARGET | 체험용 샘플 사진(`Screenshot_sg_settings`, 11/13 시험 때 넣은 것)을 고른 것으로 보임. 실제 캡처로 다시 하니 정상 |

**CI**: 파일 문법(YAML)만 확인. GitHub에 올려야 실제로 도는지 알 수 있다. Flutter 3.47.9가 CI 설치 목록에 있는지, `--config-only`로 gradlew가 생기는지도 그때 확인.

## 5. 남은 것

- **팀 확인**: 협업규격_최종 4.3 #8은 Firebase(선택)이지만, 일정_현실검토에 "지금 뺀다"는 제안이 있었다. 채택 기록(검토 결론 13장)은 없다. 넣을지 PR에서 확인한다. 빼기로 하면 bootstrap 한 줄을 `FakeMapUpdater`로 되돌린다
- CI 실제 실행 확인 (push 뒤)
- 팀원이 맵 갱신을 쓰려면 `firebase_config.json`을 따로 받아야 한다 (공개 저장소라 올리지 않음)
- Firestore에 지금 올린 판(`settings-2026-11-30`)은 앱에 든 맵과 내용이 같고 revision만 다르다 (갱신 확인용). 실제로 맵을 고칠 때는 `firebase_release/`를 새로 만들어 올린다
- 설정 화면에 "내려받은 맵 사용 중" 표시는 화면 담당(지형주)과 정할 일
- 서명 검증 없음
