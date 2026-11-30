import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/features/guidance_map/data/feature_map.dart';
import 'package:screen_guide/features/guidance_map/data/map_release.dart';

// firebase_release/latest.json = Firestore `feature_maps/latest` 문서에 올리는 값 그대로.
// 콘솔에 붙여 넣기 전에 앱의 검사(형식·해시·규칙·revision)를 통과하는지 여기서 먼저 확인한다.

void main() {
  test('배포 값이 앱의 맵 갱신 검사를 모두 통과한다', () {
    final fields = jsonDecode(
      File('firebase_release/latest.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final r = MapRelease.fromFields(fields);
    expect(r.schemaVersion, FeatureMap.supportedSchemaVersion);
    expect(
      sha256.convert(utf8.encode(r.mapText)).toString(),
      r.sha256,
      reason: '맵 글을 바꾸면 sha256도 다시 계산해야 한다',
    );
    final map = FeatureMap.parse(r.mapText);
    expect(map.revision, r.revision);
  });
}
