# 최종 · MapUpdater (Firebase에서 기능 맵 갱신) + 실제 앱 맵

2026-11-30 · 최정혁 · 브랜치 `feat/real-map` (로컬, 아직 PR 전)
작업 기록: `../ai_log/2026-11-30_real-map-firebase-ci.md` · 설계: `../데이터_입출력_설계.md` 5장

## 하는 일

1. **실제 앱 맵**: Android 설정 앱 맵(화면 5개·기능 3개, 내용 강민준)을 JSON(`assets/feature_maps/settings_v1.json`)으로 앱에 넣었다.
2. **맵 갱신**: 앱을 켤 때 Firebase Firestore에서 새 맵이 있는지 보고, 검사를 통과하면 기기에 저장해 바꿔 쓴다. 앱을 다시 내지 않아도 안내 내용을 고칠 수 있다.

## 쓰는 법

| 항목 | 내용 |
|---|---|
| 포트 | `MapUpdater.checkForUpdate()` → `MapUpdateResult{status, revision}` (앱 시작 때 흐름이 부름, 기다리지 않음) |
| 구현 | `guidance_map/data/remote_map_updater.dart` — `RemoteMapUpdater`, 받는 곳 `FirestoreMapReleaseSource` |
| 조립 | `app/bootstrap.dart`: **`FAKE_ANALYZER=false`면** 설정 앱 맵 + `RemoteMapUpdater`, 가짜 분석기면 체험용 맵 + `FakeMapUpdater` |
| 실행 | `flutter run --dart-define=FAKE_ANALYZER=false --dart-define-from-file=firebase_config.json` |

## Firebase 설정 (프로젝트 `screen-guide-306ee`)

- Firestore 문서 **`feature_maps/latest`**: `schemaVersion`(int64) · `revision`(string) · `sha256`(string, `map` 글의 SHA-256) · `map`(string, 맵 JSON 글)
- 보안 규칙: `feature_maps`만 **읽기 허용, 쓰기 금지**. 나머지는 모두 막음
- 연결 값: `screen_guide/firebase_config.json` (**git에 올리지 않음** — 공개 저장소). 없으면 맵 갱신만 offline으로 넘어가고 앱은 앱에 든 맵으로 동작
- Android `google-services.json`·Gradle 설정은 쓰지 않는다 (Dart에서 연결, `android/` 폴더 변경 없음)

## 결과

| 상황 | status | 맵 |
|---|---|---|
| 배포된 문서 없음 / 같거나 **더 오래된** revision | `upToDate` | 그대로 |
| 새 revision, 해시·형식·규칙·revision 검사 통과 | `updated` | 새 맵 (기기에 원자 저장, 앱 재시작 후에도 유지) |
| 인터넷 없음·시간 초과·Firebase 설정 없음 | `offline` | 그대로 |
| 해시 불일치, 문서·맵 형식 오류, 규칙 위반, revision 불일치, 저장 실패 | `rejected` | 그대로 |

예외를 밖으로 던지지 않는다. 동시에 여러 번 불러도 한 번만 받는다. 서명 검증은 없다.

**어느 판을 쓰나**: revision 끝의 날짜(`YYYY-MM-DD`, 뒤에 `.n` 가능)로 새것을 판단한다(`FeatureMap.compareRevisions`). 앱 안 맵과 받아 둔 맵 중 **더 새 판**을 쓰고, 받아 둔 것이 오래되면 지운다(앱 업데이트로 앱 안 맵이 새것이 된 경우). 그래서 revision은 **날짜가 커지게** 짓는다.

## 맵을 새로 배포하는 법

1. 맵 JSON을 고치고 `revision`을 새 값으로 바꾼다.
2. 한 줄로 줄인 글의 SHA-256을 계산해 `firebase_release/latest.json`과 `map_붙여넣기.txt`를 만든다.
3. `flutter test test/features/guidance_map/data/firebase_release_file_test.dart`로 값이 검사를 통과하는지 확인한다.
4. Firestore 콘솔에서 `feature_maps/latest`의 네 필드를 바꾼다.

## 확인

- 시험: 맵 갱신 21건(최신·문서 없음·갱신·재시작 유지·오프라인·거부 6가지·이미 받은 맵 유지·동시 호출·문서 형식·설정 없음), 실제 맵 JSON = Dart 맵, 올린 값 검사, 맵 공용 시험(실제 맵). 전체 432건 통과.
- Firestore를 REST로 직접 읽어 필드 유형·해시·보안 규칙 확인.
- Android 36 에뮬레이터: 앱 시작 때 Firestore에서 `settings-2026-11-30`을 받아 저장, 실제 설정 앱 캡처로 화면 인식과 대상 찾기 동작, 설정 탭에 받은 버전 표시, **비행기 모드로 다시 켜도 멈추지 않고 받아 둔 맵 유지**, 앱 업데이트 흉내(앱 안 판이 더 새것)에서 앱 맵 사용·예전 판 삭제·오래된 판 안 받음. **실기기 미확인.**

## 한계

- 팀 확인 필요: 일정_현실검토의 "Firebase 맵 갱신 지금 뺀다" 제안은 채택 기록이 없다. 빼기로 하면 bootstrap의 `mapUpdater` 한 줄만 `FakeMapUpdater`로 되돌리면 된다
- 서명 검증 없음 (키 관리 필요)
- 팀원은 `firebase_config.json`을 따로 받아야 맵 갱신을 쓴다
- 설정 앱 맵은 "보험용 대상 앱"(강민준 주석). 최종 대상 앱이 바뀌면 맵 JSON과 Firestore 문서를 새로 만든다
