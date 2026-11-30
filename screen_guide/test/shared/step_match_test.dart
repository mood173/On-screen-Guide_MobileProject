// 단계 맞추기 함수 — 협업규격 4.2 6번 "맞추기 함수 시험 3경우", 검토 결론 4-2 4번 "①②③을 각각".

import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/shared/step_match.dart';

void main() {
  // 단계 0~3의 화면: A, B, A, C (A 화면이 두 번 나오는 기능)
  const steps = ['A', 'B', 'A', 'C'];
  int? match(int current, String screen) =>
      matchStep(steps, current: current, screenId: screen);

  group('① 지금 단계부터 뒤로, 화면이 같은 첫 단계', () {
    test('지금 단계의 화면을 올리면 그 단계 그대로', () {
      expect(match(1, 'B'), 1);
    });

    test('앞으로 건너뛴 화면을 올리면 그 단계로', () {
      expect(match(1, 'C'), 3);
    });

    test('같은 화면이 뒤에 여럿이면 가장 가까운(첫) 것', () {
      expect(match(0, 'A'), 0);
      expect(match(1, 'A'), 2, reason: '앞의 0번보다 뒤의 2번이 먼저 (①이 ②보다 먼저)');
    });
  });

  group('② 없으면 지금 단계 앞에서, 화면이 같은 마지막 단계', () {
    test('되돌아간 화면을 올리면 앞 단계로', () {
      expect(match(3, 'B'), 1);
    });

    test('같은 화면이 앞에 여럿이면 가장 가까운(마지막) 것', () {
      expect(match(3, 'A'), 2);
    });
  });

  group('③ 그래도 없으면 null (이 기능의 화면이 아니에요)', () {
    test('기능에 없는 화면', () {
      expect(match(1, 'D'), isNull);
      expect(match(0, 'D'), isNull);
    });
  });

  group('가장자리', () {
    test('화면 ID는 글자 전체가 같아야 한다 (앞부분만 같은 앱.화면 이름)', () {
      // 화면 ID는 `앱.화면` 모양(협업규격 3.2)이라 앞부분이 겹치는 이름이 생길 수 있다.
      const real = ['app.list_detail', 'app.list'];
      expect(matchStep(real, current: 0, screenId: 'app.list'), 1);
      expect(matchStep(real, current: 0, screenId: 'app'), isNull);
      expect(matchStep(real, current: 0, screenId: 'app.list_'), isNull);
    });

    test('단계가 하나뿐', () {
      expect(matchStep(['A'], current: 0, screenId: 'A'), 0);
      expect(matchStep(['A'], current: 0, screenId: 'B'), isNull);
    });

    test('빈 목록이면 null', () {
      expect(matchStep(const [], current: 0, screenId: 'A'), isNull);
    });

    test('지금 단계가 범위 밖이어도 깨지지 않는다', () {
      expect(match(-1, 'A'), 0, reason: '0번부터 찾는다');
      expect(match(9, 'A'), 2, reason: '끝을 지났으면 끝에서부터 앞으로 (②)');
      expect(match(4, 'C'), 3);
    });
  });
}
