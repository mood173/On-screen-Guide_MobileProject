// 단계 맞추기 (협업규격_최종 3.4, 분석AI_제작범위 4-1).
// 구현이 하나뿐인 순수 계산이라 함수로 둔다. 흐름(guide_flow)에 연결하는 일은 지형주가 한다.

import 'package:screen_guide/features/guidance_map/domain/guidance.dart';

/// 안내 도중 사용자가 올린 화면 [screenId]에 맞는 단계 번호. 맞는 단계가 없으면 null
/// (화면은 "이 기능의 화면이 아니에요").
///
/// ① [current] 이후(포함)에서 screenId가 같은 **첫** 단계
/// ② 없으면 [current] 이전에서 screenId가 같은 **마지막** 단계
/// ③ 그래도 없으면 null
///
/// 앞쪽을 먼저 보는 이유: 사용자는 보통 다음 화면으로 넘어간 것이다. 같은 화면의 단계가 연달아
/// 있으면 ①에 의해 지금 단계에 머문다. [current]가 범위 밖이면 가까운 끝으로 맞춰 계산한다.
int? alignStep(List<GuideStep> steps, int current, String screenId) {
  if (steps.isEmpty) return null;
  final from = current.clamp(0, steps.length - 1);
  for (var i = from; i < steps.length; i++) {
    if (steps[i].screenId == screenId) return i;
  }
  for (var i = from - 1; i >= 0; i--) {
    if (steps[i].screenId == screenId) return i;
  }
  return null;
}
