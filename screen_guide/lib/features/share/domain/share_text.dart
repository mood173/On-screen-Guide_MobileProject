// 공유 텍스트 만들기 (분석AI_제작범위 4-2, 협업규격_최종 4.2 7번).
//
// 재료는 기능 제목과 단계 문구뿐이다. 둘 다 기능 맵에 사람이 써 둔 글이다.
// 인자에 분석 결과(인식 요소, 개인정보 후보)가 없어서 화면에서 읽은 글자가 섞일 길이 없다.
// 이것이 이 함수를 따로 두는 이유다. 흐름에 연결하는 일은 지형주가 한다.

/// 공유할 글. 예:
/// ```
/// [화면길잡이] 글자 크기 바꾸기
/// 1. 디스플레이 및 터치를 눌러 주세요
/// 2. 디스플레이 크기 및 텍스트를 눌러 주세요
/// ```
/// 빈 단계 문구는 건너뛰고 번호는 남은 것끼리 매긴다.
String buildShareText(String actionTitle, List<String> stepInstructions) {
  final steps = stepInstructions
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  return [
    '[화면길잡이] ${actionTitle.trim()}',
    for (var i = 0; i < steps.length; i++) '${i + 1}. ${steps[i]}',
  ].join('\n');
}
