import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 내려받은 기능 맵을 기기에 두는 곳. 포트가 아니라 [AssetGuidanceRepository]와
/// [RemoteMapUpdater]가 함께 쓰는 안쪽 도구다.
///
/// 위치: 앱 전용 지원 폴더(`getApplicationSupportDirectory()`)의 `feature_map/downloaded.json`.
/// 다른 앱은 읽을 수 없고, 앱을 지우면 함께 지워진다.
///
/// 쓰기는 **원자적**이다: 임시 파일에 다 쓴 뒤 이름을 바꾼다. 중간에 실패해도 반쯤 쓴 맵이 남지 않고
/// 이전 맵이 그대로 있다 (BE 5.2 "임시 저장 뒤 교체, 실패 시 기존 유지").
class DownloadedMapStore {
  DownloadedMapStore({Future<Directory> Function()? baseDir})
    : _baseDir = baseDir ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _baseDir;

  static const folder = 'feature_map';
  static const fileName = 'downloaded.json';

  Future<File> _file() async {
    final dir = Directory(
      '${(await _baseDir()).path}${Platform.pathSeparator}$folder',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$fileName');
  }

  /// 내려받은 맵 글. 없거나 읽지 못하면 null.
  Future<String?> read() async {
    try {
      final f = await _file();
      return await f.exists() ? await f.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  /// 맵 글을 원자적으로 저장한다. 실패하면 [FileSystemException] — 부르는 쪽이 잡는다.
  Future<void> write(String text) async {
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(f.path);
  }

  /// 내려받은 맵을 지운다 (앱에 든 맵으로 돌아간다).
  Future<void> clear() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
    } catch (_) {
      // 지우지 못해도 다음에 다시
    }
  }
}
