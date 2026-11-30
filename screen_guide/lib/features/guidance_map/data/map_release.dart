/// 배포된 기능 맵 한 판. 서버(Firestore)의 `feature_maps/latest` 문서 하나에 해당한다.
///
/// | 필드 | 뜻 |
/// |---|---|
/// | `schemaVersion` | 맵 형식 버전 (지금 1) |
/// | `revision` | 맵 판 이름. 기기에서 쓰는 것과 같으면 받지 않는다 |
/// | `sha256` | `map` 글(UTF-8 바이트)의 SHA-256, 소문자 16진수 |
/// | `map` | 맵 JSON 글 (`assets/feature_maps/schema_v1.json` 형식) |
class MapRelease {
  const MapRelease({
    required this.schemaVersion,
    required this.revision,
    required this.sha256,
    required this.mapText,
  });

  final int schemaVersion;
  final String revision;
  final String sha256;
  final String mapText;

  /// 서버 문서 값에서 만든다. 필드가 없거나 타입이 틀리면 [FormatException].
  static MapRelease fromFields(Map<String, Object?> f) {
    final v = f['schemaVersion'], r = f['revision'], h = f['sha256'];
    final m = f['map'];
    if (v is! int || r is! String || r.isEmpty || m is! String || m.isEmpty) {
      throw const FormatException('필수 필드가 없거나 타입이 틀림');
    }
    if (h is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(h)) {
      throw const FormatException('sha256 형식');
    }
    return MapRelease(schemaVersion: v, revision: r, sha256: h, mapText: m);
  }
}

/// 배포된 맵을 가져오는 곳. 포트가 아니라 [RemoteMapUpdater] 안쪽 도구다 (시험에서 바꿔 끼운다).
abstract interface class MapReleaseSource {
  /// 최신 배포판. 배포된 것이 없으면 null.
  /// 연결 실패는 [MapSourceUnavailable], 문서 형식 오류는 [FormatException].
  Future<MapRelease?> latest();
}

/// 서버에 닿지 못함 (인터넷 없음, 시간 초과, Firebase 설정 없음).
class MapSourceUnavailable implements Exception {
  const MapSourceUnavailable(this.reason);
  final String reason;

  @override
  String toString() => 'MapSourceUnavailable: $reason';
}
