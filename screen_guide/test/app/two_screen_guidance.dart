// 시험 안에서만 쓰는 "두 화면에 걸친 기능" (협업규격 4.2 6번 "두 화면에 걸친 기능을 끝까지 진행").
// 진짜 앱 맵(assets/feature_maps, 최정혁·강민준)과 데모 맵(DemoGuidance)은 건드리지 않는다 — 기능 3개가 모두 한 화면이라
// 다른 화면의 단계를 시험하려고 여기서만 만든다. 화면 두 개는 데모 맵의 것을 그대로 써서 가짜 분석기가 알아본다.

import 'package:screen_guide/features/guidance_map/data/demo_guidance.dart';
import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/shared/contracts/analysis.dart';

/// 1단계: 설정 화면 "디스플레이" → 2단계: 대화 화면 "보내기".
/// 기능 맵 규칙(협업규격 3.2)을 지킨다: 단계 5개 이하, 단계 화면은 맵 조각에 있음, 첫 단계 화면 = 기능의 시작 화면,
/// 선택자는 그 화면에서 한 줄로 읽히는 글자.
const twoScreenAction = GuideAction(
  actionId: 'test.two_screens',
  screenId: 'demo.settings',
  title: '두 화면 기능',
  description: '설정에서 시작해 대화 화면에서 끝나요',
  steps: [
    GuideStep(
      screenId: 'demo.settings',
      selector: '디스플레이',
      instruction: '디스플레이를 눌러주세요',
      result: '다음 화면이 열려요.',
    ),
    GuideStep(
      screenId: 'demo.chat',
      selector: '보내기',
      instruction: '보내기를 눌러주세요',
      result: '메시지가 보내져요.',
    ),
  ],
);

/// 화면을 오가는 세 단계 기능: 설정 → 대화 → 설정. 3단계 선택자는 설정 사진에 **없는** 글자라
/// 찾으면 NO_TARGET이 난다 — 늦게 온 응답이 다른 단계를 덮는지 보려고 (6-2 점검에서 찾은 길).
const roundTripAction = GuideAction(
  actionId: 'test.round_trip',
  screenId: 'demo.settings',
  title: '화면 왕복 기능',
  description: '설정 → 대화 → 설정',
  steps: [
    GuideStep(
      screenId: 'demo.settings',
      selector: '디스플레이',
      instruction: '디스플레이를 눌러주세요',
      result: '',
    ),
    GuideStep(
      screenId: 'demo.chat',
      selector: '보내기',
      instruction: '보내기를 눌러주세요',
      result: '',
    ),
    GuideStep(
      screenId: 'demo.settings',
      selector: '화면에없는글자',
      instruction: '없는 메뉴를 눌러주세요',
      result: '',
    ),
  ],
);

/// 설정 화면에서는 두 화면 기능과 화면 왕복 기능, 그 밖의 화면은 데모 맵 그대로.
class TwoScreenGuidance implements GuidanceRepository {
  const TwoScreenGuidance();

  @override
  Future<GuidanceFragment> fragment() async => DemoGuidance.fragment;

  @override
  Future<List<GuideAction>> actionsFor(String screenId) async =>
      screenId == twoScreenAction.screenId
      ? const [twoScreenAction, roundTripAction]
      : DemoGuidance.forScreen(screenId);

  @override
  Future<String> activeRevision() async => 'two-screens';
}
