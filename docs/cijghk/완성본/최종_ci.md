# 최종 · CI (GitHub Actions 자동 시험)

2026-11-30 · 최정혁 · 브랜치 `feat/real-map` (로컬, 아직 PR 전)
작업 기록: `../ai_log/2026-11-30_real-map-firebase-ci.md`

## 하는 일

PR을 올리거나 main에 합칠 때마다 GitHub가 자동으로 시험을 돌려, 결과를 PR 화면의 "Checks"에 보여 준다 (협업규격_최종 4.3 #9). 누가 시험을 안 돌리고 합쳐도 깨진 것을 바로 알 수 있다.

## 내용 (`.github/workflows/ci.yml`)

| 작업 | 하는 일 |
|---|---|
| `flutter` | Flutter 3.47.9(팀 공통) 설치 → `flutter pub get` → `flutter analyze` → `flutter test` (기록 DB 시험용 SQLite 설치 포함) |
| `kotlin` | Java 17 + Flutter → Gradle 설정 생성(`flutter build apk --config-only`, gradlew가 없으면 debug 빌드) → `./gradlew :app:testDebugUnitTest` |

- 실행 시점: PR, main push, Actions 탭에서 손으로
- 같은 PR에 새 커밋이 오면 앞 실행은 취소
- 기기가 필요한 시험(androidTest, 실제 카메라·갤러리)은 돌리지 않는다
- Firebase 연결 값은 넘기지 않는다 — 시험은 Firebase 없이 돈다

## 확인

- YAML 문법만 확인. **GitHub에 올린 뒤 실제로 도는지 확인해야 한다.**
- 확인할 것: Flutter 3.47.9 설치, `--config-only`로 gradlew 생성, Kotlin JUnit 통과
