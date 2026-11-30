import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/features/guide/ui/recovery_table.dart';
import 'package:screen_guide/shared/contracts/error_code.dart';

// 복구 표 (분석AI_제작범위 4-4): 오류 화면의 switch 문구를 표로 빼냈다. 문구는 바꾸지 않는다.
void main() {
  // 표로 빼기 전 error_screen.dart 의 switch 문구 (커밋 1f63ba2 시점) 그대로
  const before = <ErrorCode?, (String, String)>{
    ErrorCode.unknownScreen: (
      '어떤 화면인지 알 수 없어요',
      '지원하는 앱 화면인지 확인하고 화면 전체가 보이게 다시 찍어 주세요.',
    ),
    ErrorCode.noTarget: ('누를 곳을 찾지 못했어요', '화면이 바뀌었거나 흐릴 수 있어요. 추정해서 안내하지 않아요.'),
    ErrorCode.imageReadFailed: ('이미지를 열 수 없어요', '파일이 손상되었을 수 있어요. 다른 이미지를 골라 주세요.'),
    ErrorCode.noPath: ('이미지를 찾을 수 없어요', '다른 이미지를 골라 주세요.'),
    ErrorCode.permissionDenied: ('사진에 접근할 수 없어요', '기기 설정에서 이 앱의 사진 접근을 허용해 주세요.'),
    ErrorCode.analysisFailed: ('분석하지 못했어요', '잠시 후 다시 시도해 주세요.'),
    ErrorCode.timeout: ('분석하지 못했어요', '잠시 후 다시 시도해 주세요.'),
    ErrorCode.cancelled: ('분석하지 못했어요', '잠시 후 다시 시도해 주세요.'),
    null: ('분석하지 못했어요', '잠시 후 다시 시도해 주세요.'),
  };

  test('모든 오류 코드(와 null)의 문구가 표로 빼기 전과 같다', () {
    expect(before.keys.whereType<ErrorCode>().toSet(), ErrorCode.values.toSet());
    for (final e in before.entries) {
      final c = recoveryFor(e.key);
      expect((c.title, c.tip), e.value, reason: '${e.key}');
    }
  });

  test('화면이 문구를 직접 갖고 있지 않다 (표만 읽는다)', () {
    // error_screen.dart 에 표의 문구가 남아 있지 않은지
    final src = before.values.expand((v) => [v.$1, v.$2]).toSet();
    final screen = File('lib/features/guide/ui/error_screen.dart').readAsStringSync();
    for (final s in src) {
      expect(screen.contains(s), isFalse, reason: s);
    }
  });
}
