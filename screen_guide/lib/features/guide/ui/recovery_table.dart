// 복구 표 (분석AI_제작범위 4-4). 오류 화면(error_screen.dart)의 switch 문구를 자료로 빼낸 것이다.
// 문구는 바꾸지 않았다. 문구·버튼의 최종 결정과 표를 둘 곳(shared/contracts/ 또는 화면 옆)은 지형주가 정한다.
// 지금은 화면 옆에 둔다 (공동 계약 파일을 바꾸지 않으려고).

import 'package:screen_guide/shared/contracts/error_code.dart';

/// 오류 화면 한 줄: 제목과 안내.
typedef RecoveryCopy = ({String title, String tip});

/// 오류 코드 → 문구. 표에 없는 코드(ANALYSIS_FAILED, TIMEOUT, CANCELLED)와 null은 [recoveryFallback].
const Map<ErrorCode, RecoveryCopy> recoveryTable = {
  ErrorCode.unknownScreen: (
    title: '어떤 화면인지 알 수 없어요',
    tip: '지원하는 앱 화면인지 확인하고 화면 전체가 보이게 다시 찍어 주세요.',
  ),
  ErrorCode.noTarget: (
    title: '누를 곳을 찾지 못했어요',
    tip: '화면이 바뀌었거나 흐릴 수 있어요. 추정해서 안내하지 않아요.',
  ),
  ErrorCode.imageReadFailed: (
    title: '이미지를 열 수 없어요',
    tip: '파일이 손상되었을 수 있어요. 다른 이미지를 골라 주세요.',
  ),
  ErrorCode.noPath: (title: '이미지를 찾을 수 없어요', tip: '다른 이미지를 골라 주세요.'),
  ErrorCode.permissionDenied: (
    title: '사진에 접근할 수 없어요',
    tip: '기기 설정에서 이 앱의 사진 접근을 허용해 주세요.',
  ),
};

const RecoveryCopy recoveryFallback = (
  title: '분석하지 못했어요',
  tip: '잠시 후 다시 시도해 주세요.',
);

/// 화면이 부르는 것: 코드에 맞는 문구 (없으면 [recoveryFallback]).
RecoveryCopy recoveryFor(ErrorCode? code) =>
    (code == null ? null : recoveryTable[code]) ?? recoveryFallback;
