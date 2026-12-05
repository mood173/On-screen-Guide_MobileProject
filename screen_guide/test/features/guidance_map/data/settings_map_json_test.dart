import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/features/guidance_map/data/asset_guidance_repository.dart';
import 'package:screen_guide/features/guidance_map/data/feature_map.dart';
import 'package:screen_guide/features/guidance_map/data/settings_guidance.dart';

// 실제 대상 앱 맵 JSON. 설정 앱 부분의 원본은 강민준의 SettingsGuidance(Dart)이고,
// 앱은 이 JSON을 읽는다. 설정 앱 부분이 Dart와 어긋나지 않는지 글자 단위로 확인한다.
// 12/03: 네이버지도(`nmap.*`, 지형주)를 같은 JSON에 더했다 — Dart 원본에는 없으므로 설정 앱 화면만 비교한다.

String _json() =>
    File(AssetGuidanceRepository.settingsAsset).readAsStringSync();

bool _isSettings(String screenId) => screenId.startsWith('settings.');

/// JSON 판이 Dart 원본 판과 같거나 더 새것인가 (네이버를 더하며 판을 올렸다)
bool _sameOrNewer(String json, String dart) =>
    FeatureMap.compareRevisions(json, dart) >= 0;

void main() {
  test('설정 앱 맵 JSON이 맵 규칙(협업규격_최종 3.2)을 지키고 읽힌다', () {
    final map = FeatureMap.parse(_json());
    expect(
      _sameOrNewer(map.revision, SettingsGuidance.revision),
      isTrue,
      reason: map.revision,
    );
    final settings = map.apps.singleWhere(
      (a) => a.packageName == 'com.android.settings',
    );
    expect(settings.screens, hasLength(5));
    expect(settings.actions, hasLength(3));
    final nmap = map.apps.singleWhere(
      (a) => a.packageName == 'com.nhn.android.nmap',
    );
    expect(nmap.screens, hasLength(12));
    expect(nmap.actions, hasLength(9));
    expect(nmap.screens.every((s) => s.screenId.startsWith('nmap.')), isTrue);
  });

  test('JSON 맵이 SettingsGuidance(Dart)와 같다 — 조각·기능·단계 글자 단위', () async {
    final repo = AssetGuidanceRepository(source: () async => _json());
    final settingsScreens = [
      for (final s in (await repo.fragment()).screens)
        if (_isSettings(s.screenId)) s,
    ];
    // 맵에 앱이 둘이라 화면마다 앱 이름이 붙는다 (12/04). 이름은 따로 확인하고, 나머지 칸을 Dart 원본과 비교한다.
    expect(settingsScreens.every((s) => s.packageName == 'com.android.settings'), isTrue);
    final mineScreens = [
      for (final s in settingsScreens) s.toJson()..remove('packageName'),
    ];
    expect(mineScreens, [
      for (final s in SettingsGuidance.fragment.screens) s.toJson(),
    ]);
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
    expect(
      _sameOrNewer(await repo.activeRevision(), await dart.activeRevision()),
      isTrue,
    );
  });
}
