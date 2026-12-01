// Android 기본 "설정" 앱 기능 맵 (보험용 대상 앱, 2026-11-12). 팀의 최종 대상 앱은 11/15에 따로 정한다.
//
// 앵커·선택자는 에뮬레이터(Android 17, 한국어, 1080x2400) 캡처를 기기의 Kotlin 분석기(ML Kit)로 돌린
// 결과에서 골랐다: docs/MinJun/map_capture/settings/ (캡처, ocr_결과.md, map_check.json).
// 화면·앵커는 map_check.json 과 같아야 한다 (test/features/guidance_map/settings_guidance_test.dart).
//
// 고른 기준 (협업규격_최종 3.2)
// - 앵커: 그 화면에만 있는 줄, 화면마다 4개 이상, 서로 포함하지 않음. 화면 제목은 쓰지 않는다
//   (뒤로 가기 화살표와 붙어 "← 배터리"처럼 읽히는 캡처가 있고, 같은 글자가 다른 화면의 메뉴 줄로도 나온다).
// - 홈은 스크롤하면 보이는 줄이 바뀌어 모든 위치에 공통인 줄이 없다(검색창은 "a 설정 검색"으로 읽힘).
//   그래서 메뉴의 설명 줄 9개를 앵커로 두고, 어느 스크롤 위치에서도 2개 이상 보이게 했다.
// - 선택자: 실제 OCR에서 한 줄로 읽히고 그 화면에 하나뿐인 글자.

import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/shared/contracts/analysis.dart';

/// 설정 앱 [GuidanceRepository] 구현 (메모리).
class SettingsGuidanceRepository implements GuidanceRepository {
  const SettingsGuidanceRepository();

  @override
  Future<GuidanceFragment> fragment() async => SettingsGuidance.fragment;

  @override
  Future<List<GuideAction>> actionsFor(String screenId) async =>
      SettingsGuidance.actions.where((a) => a.screenId == screenId).toList();

  @override
  Future<String> activeRevision() async => SettingsGuidance.revision;
}

abstract final class SettingsGuidance {
  static const revision = 'settings-2026-12-02'; // 12/02: 트리 서명·버튼 ID 추가

  static const home = 'settings.home';
  static const display = 'settings.display';
  static const textSize = 'settings.text_size';
  static const notifications = 'settings.notifications';
  static const battery = 'settings.battery';

  // 트리 서명 (12/02, 에뮬레이터 Android 17 캡처 android/app/src/test/resources/tree/ 에서 옮김)
  // 창 제목이 화면마다 달라 제목+클래스로 확정된다. 홈만 클래스가 다르고 컨테이너 ID도 있다.
  static const _sub = 'com.android.settings.SubSettings';

  static const fragment = GuidanceFragment(
    // 12/02: 트리 경로는 ■로 찍은 앱의 패키지가 이것과 다르면 이 맵의 화면을 후보로 쓰지 않는다 (처음 보는 앱 → 모름).
    // 사진만 있는 분석은 앱을 알 수 없어 지금처럼 모든 화면을 후보로 본다.
    packageName: 'com.android.settings',
    screens: [
      ScreenAnchors(
        screenId: home,
        tree: ScreenSignature(
          titles: ['설정'],
          activities: ['com.android.settings.homepage.SettingsHomepageActivity'],
          viewIds: ['com.android.settings:id/settings_homepage_container'],
        ),
        anchors: [
          '모바일, Wi-Fi, 핫스팟',
          '블루투스, 페어링',
          '알림 기록, 대화',
          '어두운 테마, 글꼴 크기, 터치',
          '색상, 테마 아이콘, 앱 그리드',
          '언어, 동작, 시간',
          '앱 보안, 기기 잠금, 권한',
          '로그인 및 자동 완성 추천',
          '데이터 백업, 다른 기기에서 데이터 복사',
        ],
      ),
      ScreenAnchors(
        screenId: display,
        tree: ScreenSignature(titles: ['디스플레이 및 터치'], activities: [_sub]),
        anchors: ['취침 시작 시 사용 설정됩니다.', '탐색 모드', '동작 탐색', '화면 보호기'],
      ),
      ScreenAnchors(
        screenId: textSize,
        tree: ScreenSignature(titles: ['디스플레이 크기 및 텍스트'], activities: [_sub]),
        anchors: ['크기 옵션', '스타일 옵션', '텍스트를 확대 또는 축소', '텍스트 굵게 표시'],
      ),
      ScreenAnchors(
        screenId: notifications,
        tree: ScreenSignature(titles: ['알림'], activities: [_sub]),
        anchors: [
          '잠금 화면에 알림 표시',
          '알림을 읽을 수 있는 앱과 기기 제어',
          '알림 쿨다운',
          '플래시 알림',
        ],
      ),
      ScreenAnchors(
        screenId: battery,
        tree: ScreenSignature(titles: ['배터리'], activities: [_sub]),
        anchors: ['배터리 사용량', '절전 모드', '배터리 위젯', '배터리 잔량 비율'],
      ),
    ],
  );

  static const actions = [
    GuideAction(
      actionId: 'display.font_size',
      screenId: home,
      title: '글자 크기 바꾸기',
      description: '디스플레이 설정에서 글꼴 크기를 키우거나 줄여요',
      steps: [
        GuideStep(
          screenId: home,
          selector: '디스플레이 및 터치',

          viewId: 'android:id/title',
          instruction: '디스플레이 및 터치를 눌러 주세요',
          result: '밝기, 어두운 테마, 글자 크기를 바꾸는 화면이 열려요.',
        ),
        GuideStep(
          screenId: display,
          selector: '디스플레이 크기 및 텍스트',

          viewId: 'android:id/title',
          instruction: '디스플레이 크기 및 텍스트를 눌러 주세요',
          result: '글꼴 크기와 디스플레이 크기를 바꾸는 화면이 열려요.',
        ),
        GuideStep(
          screenId: textSize,
          selector: '글꼴 크기',

          viewId: 'android:id/title',
          instruction: '글꼴 크기 아래의 막대를 옮기거나 + 를 눌러 주세요',
          result: '위의 미리보기에서 바뀐 글자 크기를 바로 볼 수 있어요.',
        ),
      ],
    ),
    GuideAction(
      actionId: 'notification.app',
      screenId: home,
      title: '앱 알림 켜고 끄기',
      description: '앱마다 알림을 받을지 정해요',
      steps: [
        GuideStep(
          screenId: home,
          selector: '알림',

          viewId: 'android:id/title',
          instruction: '알림을 눌러 주세요',
          result: '알림 기록과 대화, 앱 알림을 관리하는 화면이 열려요.',
        ),
        GuideStep(
          screenId: notifications,
          // '앱 알림'은 쓰지 않는다: 스크롤해서 그 줄이 안 보이면 제목 "← 알림"이 한 글자 차이(fuzzy)로 잡힌다
          selector: '개별 앱의 알림 제어',

          viewId: 'android:id/summary',
          instruction: '앱 알림(개별 앱의 알림 제어)을 눌러 주세요',
          result: '앱 목록이 열리고, 앱마다 알림을 켜고 끌 수 있어요.',
        ),
      ],
    ),
    GuideAction(
      actionId: 'battery.saver',
      screenId: home,
      title: '절전 모드 켜기',
      description: '배터리를 오래 쓰도록 절전 모드를 켜요',
      steps: [
        GuideStep(
          screenId: home,
          selector: '배터리',

          viewId: 'android:id/title',
          instruction: '배터리를 눌러 주세요. 안 보이면 화면을 위로 밀어 주세요',
          result: '배터리 잔량과 사용량을 보는 화면이 열려요.',
        ),
        GuideStep(
          screenId: battery,
          selector: '절전 모드',

          viewId: 'android:id/title',
          instruction: '절전 모드를 눌러 주세요',
          result: '절전 모드를 켜고 끄는 화면이 열려요.',
        ),
      ],
    ),
  ];
}
