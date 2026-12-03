import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/features/guidance_map/data/asset_guidance_repository.dart';
import 'package:screen_guide/features/guidance_map/data/downloaded_map_store.dart';
import 'package:screen_guide/features/guidance_map/data/feature_map.dart';
import 'package:screen_guide/features/guidance_map/data/firestore_map_release_source.dart';
import 'package:screen_guide/features/guidance_map/data/map_release.dart';
import 'package:screen_guide/features/guidance_map/data/remote_map_updater.dart';
import 'package:screen_guide/features/guidance_map/domain/map_updater.dart';

// RemoteMapUpdater: Firestore 대신 배포판을 돌려주는 가짜 MapReleaseSource를 끼워
// 최신·갱신·오프라인·거부를 확인한다. 어떤 실패든 이전 맵을 그대로 쓰는지(원자 교체)가 핵심이다.

String _bundled() =>
    File(AssetGuidanceRepository.settingsAsset).readAsStringSync();

/// 앱에 든 설정 맵에서 revision과 첫 안내 문구만 바꾼 새 맵
String _newMap({String revision = 'settings-2026-12-10'}) {
  final j = jsonDecode(_bundled()) as Map<String, dynamic>;
  j['revision'] = revision;
  final steps =
      ((((j['apps'] as List).first as Map)['actions'] as List).first
              as Map)['steps']
          as List;
  (steps.first as Map)['instruction'] = '새 안내 문구';
  return jsonEncode(j);
}

MapRelease _release(
  String map, {
  String? revision,
  int schemaVersion = 1,
  String? sha,
}) => MapRelease(
  schemaVersion: schemaVersion,
  revision: revision ?? (jsonDecode(map) as Map)['revision'] as String,
  sha256: sha ?? sha256.convert(utf8.encode(map)).toString(),
  mapText: map,
);

class _FakeSource implements MapReleaseSource {
  _FakeSource(this.answer);
  final Object? Function() answer; // MapRelease | null | Exception
  int calls = 0;

  @override
  Future<MapRelease?> latest() async {
    calls++;
    final a = answer();
    if (a is Exception) throw a;
    return a as MapRelease?;
  }
}

void main() {
  late Directory base;
  late DownloadedMapStore store;
  late AssetGuidanceRepository repo;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('map_update_test_');
    store = DownloadedMapStore(baseDir: () async => base);
    repo = AssetGuidanceRepository(
      asset: AssetGuidanceRepository.settingsAsset,
      source: () async => _bundled(),
      store: store,
    );
  });

  tearDown(() async {
    if (await base.exists()) await base.delete(recursive: true);
  });

  RemoteMapUpdater updater(Object? Function() answer) => RemoteMapUpdater(
    guidance: repo,
    store: store,
    source: _FakeSource(answer),
  );

  Future<String> firstInstruction() async =>
      (await repo.actionsFor('settings.home')).first.steps.first.instruction;

  test('같은 revision이면 upToDate, 아무것도 저장하지 않는다', () async {
    final r = await updater(() => _release(_bundled())).checkForUpdate();
    expect(r.status, MapUpdateStatus.upToDate);
    expect(r.revision, 'settings-nmap-2026-12-03');
    expect(await store.read(), isNull);
  });

  test('배포된 맵이 없으면(문서 없음) upToDate, 이전 맵 그대로', () async {
    final r = await updater(() => null).checkForUpdate();
    expect(r.status, MapUpdateStatus.upToDate);
    expect(r.revision, 'settings-nmap-2026-12-03');
  });

  test('새 revision이면 검사 후 교체 → updated, 저장소가 새 맵을 쓴다', () async {
    final r = await updater(() => _release(_newMap())).checkForUpdate();
    expect(r.status, MapUpdateStatus.updated);
    expect(r.revision, 'settings-2026-12-10');
    expect(await repo.activeRevision(), 'settings-2026-12-10');
    expect(await firstInstruction(), '새 안내 문구');
    expect(repo.usingDownloaded, isTrue);
  });

  test('앱을 다시 켜도(새 저장소) 내려받은 맵을 쓴다', () async {
    await updater(() => _release(_newMap())).checkForUpdate();
    final again = AssetGuidanceRepository(
      asset: AssetGuidanceRepository.settingsAsset,
      source: () async => _bundled(),
      store: DownloadedMapStore(baseDir: () async => base),
    );
    expect(await again.activeRevision(), 'settings-2026-12-10');
  });

  test('배포판이 지금 것보다 오래된 판이면 받지 않는다 (upToDate)', () async {
    final older = _newMap(revision: 'settings-2026-11-01');
    final r = await updater(() => _release(older)).checkForUpdate();
    expect(r.status, MapUpdateStatus.upToDate);
    expect(r.revision, 'settings-nmap-2026-12-03');
    expect(await store.read(), isNull);
  });

  group('앱에 든 맵과 내려받은 맵 중 더 새 판을 쓴다', () {
    Future<void> saveDownloaded(String revision) =>
        store.write(_newMap(revision: revision));

    test('내려받은 맵이 더 새것이면 내려받은 맵', () async {
      await saveDownloaded('settings-2026-12-10');
      expect(await repo.activeRevision(), 'settings-2026-12-10');
      expect(repo.usingDownloaded, isTrue);
    });

    test('앱 업데이트로 앱에 든 맵이 더 새것이 되면 앱 맵을 쓰고, 예전에 받은 맵은 지운다', () async {
      await saveDownloaded('settings-2026-11-01'); // 앱 맵(12-03)보다 오래됨
      expect(await repo.activeRevision(), 'settings-nmap-2026-12-03');
      expect(repo.usingDownloaded, isFalse);
      expect(await store.read(), isNull);
    });

    test('같은 판이면 앱 맵을 쓰고 받은 맵은 지운다', () async {
      await saveDownloaded('settings-nmap-2026-12-03');
      expect(await repo.activeRevision(), 'settings-nmap-2026-12-03');
      expect(repo.usingDownloaded, isFalse);
      expect(await store.read(), isNull);
    });

    test('내려받은 맵이 깨졌으면 앱 맵', () async {
      await store.write('{깨진 맵');
      expect(await repo.activeRevision(), 'settings-nmap-2026-12-03');
    });
  });

  test('FeatureMap.compareRevisions: 끝의 날짜(.n)로 비교', () {
    int c(String a, String b) => FeatureMap.compareRevisions(a, b).sign;
    expect(c('settings-2026-11-12', 'settings-2026-11-30'), -1);
    expect(c('settings-2026-11-30', 'settings-2026-11-30'), 0);
    expect(c('settings-2026-11-30.2', 'settings-2026-11-30'), 1);
    expect(c('settings-2026-11-30.10', 'settings-2026-11-30.9'), 1);
    expect(c('2026-11-13.1', '2026-11-13'), 1, reason: '체험용 맵 revision 모양');
    expect(
      c('kakao-2026-12-01', 'settings-2026-11-30'),
      1,
      reason: '접두어가 달라도 날짜로',
    );
    expect(c('demo', 'settings-2026-11-30'), -1, reason: '날짜 없는 것은 오래된 것으로');
  });

  test('서버에 닿지 못하면 offline, 이전 맵 그대로', () async {
    final u = updater(() => const MapSourceUnavailable('인터넷 없음'));
    final r = await u.checkForUpdate();
    expect(r.status, MapUpdateStatus.offline);
    expect(r.revision, 'settings-nmap-2026-12-03');
    expect(u.lastReason, '인터넷 없음');
  });

  test('알 수 없는 오류도 밖으로 나가지 않고 offline', () async {
    final throwing = RemoteMapUpdater(
      guidance: repo,
      store: store,
      source: _ThrowingSource(),
    );
    expect((await throwing.checkForUpdate()).status, MapUpdateStatus.offline);
  });

  group('검사 실패는 rejected, 이전 맵 그대로', () {
    Future<void> rejects(Object? Function() answer) async {
      final r = await updater(answer).checkForUpdate();
      expect(r.status, MapUpdateStatus.rejected);
      expect(r.revision, 'settings-nmap-2026-12-03');
      expect(await store.read(), isNull);
      expect(await firstInstruction(), isNot('새 안내 문구'));
    }

    test('해시가 다름', () => rejects(() => _release(_newMap(), sha: '0' * 64)));

    test('배포 문서 형식이 틀림', () {
      return rejects(() => const FormatException('필드 없음'));
    });

    test('맵이 규칙을 어김 (앵커 1개)', () {
      final j = jsonDecode(_newMap()) as Map<String, dynamic>;
      ((((j['apps'] as List).first as Map)['screens'] as List).first
          as Map)['anchors'] = [
        '하나',
      ];
      final bad = jsonEncode(j);
      return rejects(() => _release(bad));
    });

    test('배포판과 맵 안의 revision이 다름', () {
      return rejects(
        () => _release(_newMap(), revision: 'settings-2099-01-01'),
      );
    });

    test('읽을 수 없는 schemaVersion', () {
      return rejects(() => _release(_newMap(), schemaVersion: 2));
    });

    test('기기에 저장하지 못함', () async {
      final broken = RemoteMapUpdater(
        guidance: repo,
        store: DownloadedMapStore(
          baseDir: () async => throw const FileSystemException('쓸 수 없음'),
        ),
        source: _FakeSource(() => _release(_newMap())),
      );
      final r = await broken.checkForUpdate();
      expect(r.status, MapUpdateStatus.rejected);
      expect(await repo.activeRevision(), 'settings-nmap-2026-12-03');
    });
  });

  test('이미 받은 맵이 있을 때 다음 갱신이 실패해도 받은 맵을 유지한다', () async {
    await updater(() => _release(_newMap())).checkForUpdate();
    final next = _newMap(revision: 'settings-2026-12-11');
    final r = await updater(() => _release(next, sha: '0' * 64))
        .checkForUpdate();
    expect(r.status, MapUpdateStatus.rejected);
    expect(r.revision, 'settings-2026-12-10');
    expect(await repo.activeRevision(), 'settings-2026-12-10');
  });

  test('동시에 두 번 불러도 한 번만 받는다', () async {
    final src = _FakeSource(() => const MapSourceUnavailable('없음'));
    final u = RemoteMapUpdater(guidance: repo, store: store, source: src);
    await Future.wait([u.checkForUpdate(), u.checkForUpdate()]);
    expect(src.calls, 1);
  });

  group('MapRelease.fromFields (Firestore 문서 값)', () {
    final ok = {
      'schemaVersion': 1,
      'revision': 'r',
      'sha256': 'a' * 64,
      'map': '{}',
    };

    test('필드가 맞으면 읽힌다', () {
      final r = MapRelease.fromFields(ok);
      expect(r.revision, 'r');
      expect(r.mapText, '{}');
    });

    for (final (why, broken) in [
      ('schemaVersion 없음', {...ok}..remove('schemaVersion')),
      ('revision 빈 문자열', {...ok, 'revision': ''}),
      ('map 없음', {...ok}..remove('map')),
      ('sha256 형식', {...ok, 'sha256': 'XYZ'}),
      ('schemaVersion 타입', {...ok, 'schemaVersion': '1'}),
    ]) {
      test('거부: $why', () {
        expect(() => MapRelease.fromFields(broken), throwsFormatException);
      });
    }
  });

  test(
    'Firebase 설정(dart-define)이 없으면 Firestore 소스는 MapSourceUnavailable',
    () async {
      expect(FirebaseConfig.isSet, isFalse, reason: '시험은 설정 없이 돈다');
      await expectLater(
        FirestoreMapReleaseSource().latest(),
        throwsA(isA<MapSourceUnavailable>()),
      );
    },
  );
}

class _ThrowingSource implements MapReleaseSource {
  @override
  Future<MapRelease?> latest() async => throw StateError('알 수 없는 오류');
}
