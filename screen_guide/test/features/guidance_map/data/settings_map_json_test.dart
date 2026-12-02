import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/features/guidance_map/data/asset_guidance_repository.dart';
import 'package:screen_guide/features/guidance_map/data/feature_map.dart';
import 'package:screen_guide/features/guidance_map/data/settings_guidance.dart';

// 실제 대상 앱 맵(설정 앱) JSON. 내용의 원본은 강민준의 SettingsGuidance(Dart)이고,
// 앱은 이 JSON을 읽는다. 두 곳이 어긋나지 않는지 글자 단위로 확인한다.

String _json() =>
    File(AssetGuidanceRepository.settingsAsset).readAsStringSync();

void main() {
  test('설정 앱 맵 JSON이 맵 규칙(협업규격_최종 3.2)을 지키고 읽힌다', () {
    final map = FeatureMap.parse(_json());
    expect(map.revision, SettingsGuidance.revision);
    expect(map.screens, hasLength(5));
    expect(map.actions, hasLength(3));
  });

  test('JSON 맵이 SettingsGuidance(Dart)와 같다 — 조각·기능·단계 글자 단위', () async {
    final repo = AssetGuidanceRepository(source: () async => _json());
    expect(
      (await repo.fragment()).toJson(),
      SettingsGuidance.fragment.toJson(),
    );
    final dart = const SettingsGuidanceRepository();
    for (final s in SettingsGuidance.fragment.screens) {
      final mine = await repo.actionsFor(s.screenId);
      final theirs = await dart.actionsFor(s.screenId);
      expect(mine.length, theirs.length, reason: s.screenId);
      for (var i = 0; i < theirs.length; i++) {
        final a = mine[i], b = theirs[i];
        expect(
          [a.actionId, a.screenId, a.title, a.description],
          [b.actionId, b.screenId, b.title, b.description],
        );
        expect(a.steps.length, b.steps.length, reason: a.actionId);
        for (var k = 0; k < b.steps.length; k++) {
          final x = a.steps[k], y = b.steps[k];
          expect(
            [x.screenId, x.selector, x.instruction, x.result, x.viewId, x.desc],
            [y.screenId, y.selector, y.instruction, y.result, y.viewId, y.desc],
          );
        }
      }
    }
    expect(await repo.activeRevision(), await dart.activeRevision());
  });
}
