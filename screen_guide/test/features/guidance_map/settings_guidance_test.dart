import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/features/analyze/data/fake_analyzer.dart';
import 'package:screen_guide/features/guidance_map/data/settings_guidance.dart';
import 'package:screen_guide/shared/contracts/analysis.dart';

import '../../ports/port_contracts.dart';

// 설정 앱 기능 맵 (보험용 대상 앱).
// docs/MinJun/map_capture/settings/ 의 자료는 에뮬레이터에서 Kotlin 분석기(ML Kit)로 만든 것이다:
//   ocr_dump.json  캡처별 인식 줄 (CaptureOcrTest.ocr_dump)
//   map_check.json 기기 확인에 쓴 맵과 캡처별 기대값 (CaptureOcrTest.map_check 의 입력)
const _dir = '../docs/MinJun/map_capture/settings';

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('$_dir/$name').readAsStringSync()) as Map<String, dynamic>;

void main() {
  guidanceRepositoryContract('설정 앱', () => const SettingsGuidanceRepository());

  final check = _json('map_check.json');
  final dump = {
    for (final c in jsonDecode(File('$_dir/ocr_dump.json').readAsStringSync())
        as List)
      (c as Map)['file'] as String: [
        for (final l in c['lines'] as List)
          UiElement.fromJson(Map<String, dynamic>.from(l as Map)),
      ],
  };

  test('기기 확인에 쓴 맵(map_check.json)과 Dart 맵의 화면·앵커가 같다', () {
    final fromFile = {
      for (final s in check['screens'] as List)
        (s as Map)['screenId']: List<String>.from(s['anchors'] as List),
    };
    final fromDart = {
      for (final s in SettingsGuidance.fragment.screens) s.screenId: s.anchors,
    };
    expect(fromDart, fromFile);
  });

  test('기능 3개, 그중 하나는 화면 두 개 이상에 걸친다', () {
    expect(SettingsGuidance.actions, hasLength(3));
    final multi = SettingsGuidance.actions.where(
      (a) => a.steps.map((s) => s.screenId).toSet().length >= 2,
    );
    expect(multi.map((a) => a.actionId), contains('display.font_size'));
    expect(
      SettingsGuidance.actions
          .firstWhere((a) => a.actionId == 'display.font_size')
          .steps
          .map((s) => s.screenId)
          .toSet(),
      hasLength(3),
    );
  });

  test('단계의 선택자는 모두 map_check.json 의 캡처 기대값에 들어 있다 (기기에서 확인한 선택자만 쓴다)', () {
    final checked = <String, Set<String>>{};
    for (final c in check['captures'] as List) {
      final m = c as Map;
      checked
          .putIfAbsent(m['screenId'] as String, () => {})
          .addAll(List<String>.from(m['selectors'] as List));
    }
    for (final a in SettingsGuidance.actions) {
      for (final s in a.steps) {
        expect(
          checked[s.screenId],
          contains(s.selector),
          reason: '${a.actionId}: ${s.screenId} "${s.selector}"',
        );
      }
    }
  });

  // 같은 OCR 결과를 가짜 분석기의 규칙 복사본(R1~R3)에 넣어 Kotlin 결과(map_check_result.json)와 같은지
  group('기기 OCR 결과를 Dart 규칙으로 다시 돌림 (Kotlin과 같은 결과)', () {
    for (final c in check['captures'] as List) {
      final m = c as Map;
      final file = m['file'] as String;
      test(file, () {
        final els = dump[file]!;
        expect(
          FakeAnalyzer.identify(els, SettingsGuidance.fragment),
          m['screenId'],
        );
        for (final sel in List<String>.from(m['selectors'] as List)) {
          final t = FakeAnalyzer.findTarget(els, sel);
          expect(t?.label, sel, reason: '$file "$sel"');
          expect(t?.match, MatchKind.exact, reason: '$file "$sel"');
        }
      });
    }
  });

  test('다른 화면의 선택자로는 대상을 고르지 않는다 (화면마다 하나뿐인지)', () {
    // 각 캡처에서, 그 캡처의 기대 선택자가 아닌 다른 단계 선택자가 정확히 하나로 잡히는 경우를 모은다
    final all = {
      for (final a in SettingsGuidance.actions)
        for (final s in a.steps) s.selector,
    };
    for (final c in check['captures'] as List) {
      final m = c as Map;
      final els = dump[m['file']]!;
      for (final sel in all) {
        final t = FakeAnalyzer.findTarget(els, sel);
        if (t == null) continue;
        // 잡혔다면 그 줄이 그 글자 그대로여야 한다 (한 글자 차이로 엉뚱한 줄을 고르지 않는다)
        expect(t.match, MatchKind.exact, reason: '${m['file']} "$sel" → ${t.label}');
      }
    }
  });
}
