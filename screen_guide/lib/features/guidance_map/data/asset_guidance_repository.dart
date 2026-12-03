// ignore_for_file: prefer_initializing_formals

import 'package:flutter/services.dart';

import 'package:screen_guide/features/guidance_map/data/downloaded_map_store.dart';
import 'package:screen_guide/features/guidance_map/data/feature_map.dart';
import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/shared/contracts/analysis.dart';

/// 맵 파일 글을 읽는 함수. 기본은 앱 에셋, 시험에서는 바꿔 끼운다.
typedef MapSource = Future<String> Function();

/// [GuidanceRepository]의 진짜 구현. ── 최정혁 (협업규격_최종 4.3 #1)
///
/// 앱에 든 JSON 기능 맵(`assets/feature_maps/`)을 처음 쓸 때 한 번 읽어 메모리에 둔다.
/// 대상 앱 1~2개·기능 3개라 DB 대신 JSON으로 둔다 (일정_현실검토 3-2 [제안]).
///
/// 예외를 밖으로 던지지 않는다. 맵을 읽지 못하거나 규칙을 어기면 **빈 맵**으로 답한다
/// (화면 0개 → 분석은 UNKNOWN_SCREEN → "다시 촬영해 주세요"). 앱에 든 맵이 깨지는 것은
/// 만들 때의 실수이므로 `test/features/guidance_map/`의 시험이 먼저 잡는다.
///
/// [store]가 있으면 **내려받은 맵을 먼저** 쓴다([RemoteMapUpdater]가 검사를 마치고 저장한 것).
/// 내려받은 맵이 없거나 깨졌으면 앱에 든 맵으로 돌아간다. 갱신 뒤에는 [reload]로 다시 읽는다.
class AssetGuidanceRepository implements GuidanceRepository {
  AssetGuidanceRepository({
    this.asset = defaultAsset,
    MapSource? source,
    DownloadedMapStore? store,
  }) : _source = source,
       _store = store;

  /// 체험용 맵 (가짜 분석기의 샘플 정답과 같은 화면 ID `demo.*`)
  static const defaultAsset = 'assets/feature_maps/sample_v1.json';

  /// 실제 대상 앱 맵: Android 설정 앱 (내용 강민준, 11/12 캡처 확인 — `settings_guidance.dart`에서 옮김)
  /// + 네이버지도 `nmap.*` (내용 지형주, 12/03 에뮬레이터 확인, 팀 합의로 추가). 파일 이름은 그대로 둔다
  static const settingsAsset = 'assets/feature_maps/settings_v1.json';

  /// 읽지 못했을 때의 revision 표시
  static const unavailableRevision = 'unavailable';

  final String asset;
  final MapSource? _source;
  final DownloadedMapStore? _store;

  /// 지금 쓰는 맵이 내려받은 것인가 (설정 화면·디버깅용)
  bool usingDownloaded = false;
  Future<FeatureMap?>? _loading;

  /// 마지막으로 읽기에 실패한 이유 (설정 화면·디버깅용). 성공하면 null.
  String? loadError;

  Future<FeatureMap?> _map() => _loading ??= _load();

  /// 맵을 다시 읽게 한다 (맵 갱신 뒤). 다음 조회 때 새로 읽는다.
  void reload() => _loading = null;

  /// 앱에 든 맵과 내려받은 맵 중 **더 새 판**(revision 날짜)을 쓴다 ([FeatureMap.compareRevisions]).
  /// 앱을 업데이트해 앱에 든 맵이 더 새것이 되면, 예전에 내려받은 맵은 지운다.
  Future<FeatureMap?> _load() async {
    final bundled = await _loadBundled();
    final downloaded = await _loadDownloaded();
    if (downloaded != null &&
        (bundled == null ||
            FeatureMap.compareRevisions(downloaded.revision, bundled.revision) >
                0)) {
      usingDownloaded = true;
      loadError = null;
      return downloaded;
    }
    usingDownloaded = false;
    if (downloaded != null) await _store?.clear(); // 앱에 든 맵보다 오래됨
    return bundled;
  }

  Future<FeatureMap?> _loadBundled() async {
    try {
      final text = await (_source?.call() ?? rootBundle.loadString(asset));
      final map = FeatureMap.parse(text);
      loadError = null;
      return map;
    } catch (e) {
      loadError = e.toString();
      return null;
    }
  }

  /// 내려받은 맵. 없거나 깨졌으면 null (갱신은 검사를 통과한 것만 저장하므로 깨지는 일은 드물다).
  Future<FeatureMap?> _loadDownloaded() async {
    final text = await _store?.read();
    if (text == null) return null;
    try {
      return FeatureMap.parse(text);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<GuidanceFragment> fragment() async =>
      (await _map())?.toFragment() ??
      const GuidanceFragment(packageName: '', screens: []);

  @override
  Future<List<GuideAction>> actionsFor(String screenId) async {
    final map = await _map();
    if (map == null) return const [];
    return [
      for (final a in map.actions)
        if (a.screenId == screenId) a.toGuideAction(),
    ];
  }

  @override
  Future<String> activeRevision() async =>
      (await _map())?.revision ?? unavailableRevision;
}
