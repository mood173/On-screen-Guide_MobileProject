import 'dart:async';

import 'package:flutter/material.dart';

import 'package:screen_guide/app/app.dart';
import 'package:screen_guide/app/bootstrap.dart';
import 'package:screen_guide/app/capture_link.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final deps = bootstrap();
  final flow = deps.createFlow()..start(); // 준비 단계: 남은 복사본 청소, 맵 갱신 확인
  runApp(ScreenGuideApp(flow: flow));
  // 강민준: ■(접근성 버튼)로 화면을 찍으면 기존 "갤러리에서 선택"으로 보낸다. 진짜 분석기 모드에서만.
  if (!useFakeAnalyzer) unawaited(CaptureLink().listen(flow));
  // 앱이 내려가면 DB 연결을 닫는다 (E-10). 강제 종료면 OS가 회수한다.
  AppLifecycleListener(onDetach: () => unawaited(deps.dispose()));
}
