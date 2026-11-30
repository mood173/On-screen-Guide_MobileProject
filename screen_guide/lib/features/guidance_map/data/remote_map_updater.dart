// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:screen_guide/features/guidance_map/data/asset_guidance_repository.dart';
import 'package:screen_guide/features/guidance_map/data/downloaded_map_store.dart';
import 'package:screen_guide/features/guidance_map/data/feature_map.dart';
import 'package:screen_guide/features/guidance_map/data/firestore_map_release_source.dart';
import 'package:screen_guide/features/guidance_map/data/map_release.dart';
import 'package:screen_guide/features/guidance_map/domain/map_updater.dart';

/// [MapUpdater]의 진짜 구현. ── 최정혁 (협업규격_최종 4.3 #8, B01/B02)
///
/// 배포된 맵은 **Firebase Firestore**의 `feature_maps/latest` 문서에서 받는다([FirestoreMapReleaseSource]).
///
/// 순서 (BE 5.2):
/// 1. 최신 배포판을 받는다: `{schemaVersion, revision, sha256, map}`
/// 2. 배포된 것이 없거나 지금 쓰는 revision과 같으면 → `upToDate`
/// 3. **SHA-256 해시 → 형식·규칙(스키마) → revision 일치**를 검사
/// 4. 통과하면 기기에 원자적으로 저장하고 저장소가 새 맵을 다시 읽게 한다 → `updated`
///
/// 서버에 닿지 못하면 `offline`, 검사에 하나라도 실패하면 `rejected`.
/// **어떤 실패든 이전 맵을 그대로 쓰고**, 예외를 밖으로 던지지 않는다 (BE 6.3).
/// 서명 검증은 하지 않는다(키 관리가 필요해 이번 범위 밖) — 대신 쓰기가 막힌 Firestore 문서만 읽는다.
class RemoteMapUpdater implements MapUpdater {
  RemoteMapUpdater({
    required AssetGuidanceRepository guidance,
    required DownloadedMapStore store,
    MapReleaseSource? source,
  }) : _guidance = guidance,
       _store = store,
       _source = source ?? FirestoreMapReleaseSource();

  final AssetGuidanceRepository _guidance;
  final DownloadedMapStore _store;
  final MapReleaseSource _source;
  Future<MapUpdateResult>? _running;

  /// 마지막 결과의 이유 (설정 화면·디버깅용)
  String? lastReason;

  @override
  Future<MapUpdateResult> checkForUpdate() =>
      _running ??= _check().whenComplete(() => _running = null);

  Future<MapUpdateResult> _check() async {
    final current = await _guidance.activeRevision();
    MapUpdateResult keep(MapUpdateStatus s, String why) {
      lastReason = why;
      return MapUpdateResult(s, current);
    }

    // 1. 최신 배포판
    final MapRelease? release;
    try {
      release = await _source.latest();
    } on MapSourceUnavailable catch (e) {
      return keep(MapUpdateStatus.offline, e.reason);
    } on FormatException catch (e) {
      return keep(MapUpdateStatus.rejected, '배포 문서 형식: ${e.message}');
    } catch (e) {
      return keep(MapUpdateStatus.offline, '$e');
    }

    // 2. 배포된 것이 없거나 이미 최신
    if (release == null) return keep(MapUpdateStatus.upToDate, '배포된 맵 없음');
    // 지금 쓰는 판보다 새것일 때만 받는다 (같거나 오래된 판은 받지 않는다)
    if (FeatureMap.compareRevisions(release.revision, current) <= 0) {
      return keep(MapUpdateStatus.upToDate, '이미 최신');
    }
    if (release.schemaVersion != FeatureMap.supportedSchemaVersion) {
      return keep(MapUpdateStatus.rejected, '읽을 수 없는 schemaVersion');
    }

    // 3. 해시 → 형식·규칙 → revision 일치
    if (sha256.convert(utf8.encode(release.mapText)).toString() !=
        release.sha256) {
      return keep(MapUpdateStatus.rejected, '해시 불일치');
    }
    try {
      final map = FeatureMap.parse(release.mapText);
      if (map.revision != release.revision) {
        return keep(MapUpdateStatus.rejected, 'revision 불일치');
      }
    } on FeatureMapException catch (e) {
      return keep(MapUpdateStatus.rejected, e.message);
    }

    // 4. 원자 교체
    try {
      await _store.write(release.mapText);
    } catch (e) {
      return keep(MapUpdateStatus.rejected, '저장 실패: $e');
    }
    _guidance.reload();
    lastReason = null;
    return MapUpdateResult(
      MapUpdateStatus.updated,
      await _guidance.activeRevision(),
    );
  }
}
