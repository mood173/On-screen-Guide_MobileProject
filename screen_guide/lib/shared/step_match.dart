/// 단계 맞추기 (협업규격 4.2 6번, 3.4 끝 / 검토 결론 4-2 3·4번).
///
/// 안내 중에 사용자가 화면을 새로 올렸을 때, 그 화면이 고른 기능의 **몇 단계 화면인가**를 찾는다.
///
/// - [stepScreens]: 단계마다 그 단계를 하는 화면 ID (`GuideStep.screenId`를 차례대로)
/// - [current]: 지금 단계 번호 (0부터)
/// - [screenId]: 올린 사진의 화면 ID
///
/// 규칙:
///   ① 지금 단계부터 뒤로 가며, 화면이 같은 **첫** 단계
///   ② 없으면 지금 단계 앞에서, 화면이 같은 **마지막** 단계 (사용자가 되돌아간 경우)
///   ③ 그래도 없으면 null — "이 기능의 화면이 아니에요"
///
/// 단계 자료형(`GuideStep`)이 아니라 화면 ID 글자만 받는다: `shared/`는 `features/`를 보지 않는다
/// (팀 의존 규칙, test/architecture). 부르는 쪽이 단계 목록에서 화면 ID만 뽑아 넘긴다.
/// 구현이 하나뿐인 순수 계산이라 인터페이스 없이 함수로 둔다 (협업규격 3장 공통 규칙 4).
int? matchStep(
  List<String> stepScreens, {
  required int current,
  required String screenId,
}) {
  final n = stepScreens.length;
  // 지금 단계가 범위 밖이어도 깨지지 않게 0..n 안으로 (n이면 ①은 건너뛰고 ②가 끝에서부터 찾는다)
  final from = current < 0 ? 0 : (current > n ? n : current);

  // ① 지금 단계부터 뒤로
  for (var i = from; i < n; i++) {
    if (stepScreens[i] == screenId) return i;
  }
  // ② 지금 단계 앞에서, 가까운 것부터 (= 화면이 같은 마지막 단계)
  for (var i = from - 1; i >= 0; i--) {
    if (stepScreens[i] == screenId) return i;
  }
  // ③ 없음
  return null;
}
