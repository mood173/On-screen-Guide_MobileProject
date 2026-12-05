import 'dart:convert';

import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/shared/contracts/analysis.dart';

/// 기능 맵 파일의 저장 모양 (schema v1). ── 최정혁
///
/// 데이터 구현 **안쪽**에서만 쓴다 (협업규격_최종 7장). 화면·흐름에는 [GuideAction]·[GuideStep]·
/// [GuidanceFragment]만 나간다. 형식은 `assets/feature_maps/schema_v1.json`에 적어 두었다.
class FeatureMap {
  const FeatureMap({
    required this.schemaVersion,
    required this.revision,
    required this.apps,
  });

  final int schemaVersion;
  final String revision;
  final List<AppGuide> apps;

  static const supportedSchemaVersion = 1;

  /// revision 끝의 날짜 `YYYY-MM-DD`(뒤에 `.n` 가능)로 어느 판이 새것인지 비교한다.
  /// 예: `settings-2026-11-12` < `settings-2026-11-30` < `settings-2026-11-30.2`.
  /// 날짜가 없는 revision은 날짜가 있는 것보다 오래된 것으로 보고, 둘 다 없으면 글자 순.
  /// 그래서 revision은 **날짜가 커지게** 짓는다 (`schema_v1.json` 설명).
  static int compareRevisions(String a, String b) {
    final ka = _revisionKey(a), kb = _revisionKey(b);
    if (ka == null && kb == null) return a.compareTo(b);
    if (ka == null) return -1;
    if (kb == null) return 1;
    final byDate = ka.$1.compareTo(kb.$1);
    return byDate != 0 ? byDate : ka.$2.compareTo(kb.$2);
  }

  static final _revisionDate = RegExp(r'(\d{4}-\d{2}-\d{2})(?:\.(\d+))?$');

  static (String, int)? _revisionKey(String r) {
    final m = _revisionDate.firstMatch(r);
    if (m == null) return null;
    return (m.group(1)!, int.parse(m.group(2) ?? '0'));
  }

  /// JSON 글을 읽고 규칙을 확인한다. 하나라도 어기면 [FeatureMapException] — 맵 전체를 거부한다.
  static FeatureMap parse(String source) {
    final Object? j;
    try {
      j = jsonDecode(source);
    } on FormatException catch (e) {
      throw FeatureMapException('JSON이 아니다: ${e.message}');
    }
    final map = FeatureMap._fromJson(_obj(j, '맵'));
    map._checkRules();
    return map;
  }

  factory FeatureMap._fromJson(Map<String, Object?> j) {
    final version = _int(j, 'schemaVersion');
    if (version != supportedSchemaVersion) {
      throw FeatureMapException(
        'schemaVersion $version은 읽을 수 없다 (지원: $supportedSchemaVersion)',
      );
    }
    return FeatureMap(
      schemaVersion: version,
      revision: _str(j, 'revision', nonEmpty: true),
      apps: _list(
        j,
        'apps',
        minItems: 1,
      ).map((e) => AppGuide._fromJson(_obj(e, 'apps[]'))).toList(),
    );
  }

  Iterable<ScreenDef> get screens => apps.expand((a) => a.screens);
  Iterable<ActionDef> get actions => apps.expand((a) => a.actions);

  /// 분석 요청에 넣을 맵 조각. 지원하는 모든 앱의 화면을 담는다 (스크린샷만으로는 앱을 알 수 없다).
  /// packageName: 앱이 하나면 그 이름, 여럿이면 빈 문자열 (협업규격_최종 3.3 [제안]).
  GuidanceFragment toFragment() => GuidanceFragment(
    packageName: apps.length == 1 ? apps.single.packageName : '',
    screens: [
      // 앱이 여럿이면 위 칸이 비므로 화면마다 앱 이름을 같이 보낸다 (12/04). 분석기가 화면 단위로 앱을 가른다.
      // 앱이 하나면 지금까지와 같은 모양(화면에 앱 이름 없음)으로 보낸다.
      for (final a in apps)
        for (final s in a.screens)
          ScreenAnchors(
            screenId: s.screenId,
            anchors: s.anchors,
            tree: s.tree,
            packageName: apps.length > 1 ? a.packageName : '',
          ),
    ],
  );

  /// 협업규격_최종 3.2 "기능 맵 규칙" 중 한 항목 안에서 확인할 수 없는 것들.
  void _checkRules() {
    final screenIds = <String>{};
    for (final s in screens) {
      if (!screenIds.add(s.screenId)) {
        throw FeatureMapException('화면 ID가 겹친다: ${s.screenId}');
      }
    }
    final actionIds = <String>{};
    for (final a in actions) {
      if (!actionIds.add(a.actionId)) {
        throw FeatureMapException('기능 ID가 겹친다: ${a.actionId}');
      }
      for (final st in a.steps) {
        if (!screenIds.contains(st.screenId)) {
          throw FeatureMapException(
            '${a.actionId}: 단계 화면 ${st.screenId}가 맵에 없다',
          );
        }
      }
    }
  }
}

class AppGuide {
  const AppGuide({
    required this.packageName,
    required this.locale,
    this.versionMin,
    this.versionMax,
    required this.screens,
    required this.actions,
  });

  final String packageName;
  final String locale;
  final String? versionMin, versionMax;
  final List<ScreenDef> screens;
  final List<ActionDef> actions;

  factory AppGuide._fromJson(Map<String, Object?> j) => AppGuide(
    packageName: _str(j, 'packageName'),
    locale: j['locale'] == null ? 'ko-KR' : _str(j, 'locale'),
    versionMin: _strOrNull(j, 'versionMin'),
    versionMax: _strOrNull(j, 'versionMax'),
    screens: _list(
      j,
      'screens',
      minItems: 1,
    ).map((e) => ScreenDef._fromJson(_obj(e, 'screens[]'))).toList(),
    actions: _list(
      j,
      'actions',
    ).map((e) => ActionDef._fromJson(_obj(e, 'actions[]'))).toList(),
  );
}

/// 화면 하나: 식별 글자(앵커) 목록. 채널 JSON의 `guidance.screens[]`와 같은 이름.
class ScreenDef {
  const ScreenDef({required this.screenId, required this.anchors, this.tree});

  final String screenId;
  final List<String> anchors;

  /// 트리 서명 (선택, 강민준 12/02). ■로 찍은 트리의 창 제목·화면 클래스·버튼 ID.
  final ScreenSignature? tree;

  factory ScreenDef._fromJson(Map<String, Object?> j) {
    final id = _id(j, 'screenId');
    final anchors = _list(
      j,
      'anchors',
      minItems: 2,
    ).map((e) => _text(e, '$id 앵커')).toList();
    for (final a in anchors) {
      for (final b in anchors) {
        if (a != b && b.contains(a)) {
          throw FeatureMapException('$id: 앵커 "$a"가 "$b" 안에 들어 있다 (서로 포함 금지)');
        }
      }
    }
    if (anchors.toSet().length != anchors.length) {
      throw FeatureMapException('$id: 앵커가 겹친다');
    }
    return ScreenDef(screenId: id, anchors: anchors, tree: _signature(j, id));
  }
}

class ActionDef {
  const ActionDef({
    required this.actionId,
    required this.title,
    required this.description,
    required this.supportLevel,
    required this.steps,
  });

  final String actionId;
  final String title;
  final String description;

  /// 'verified' | 'draft'
  final String supportLevel;
  final List<StepDef> steps;

  /// 시작 화면 = 첫 단계의 화면. 파일에 따로 적지 않아 두 값이 어긋날 수 없다.
  String get screenId => steps.first.screenId;

  factory ActionDef._fromJson(Map<String, Object?> j) {
    final id = _id(j, 'actionId');
    final level = j['supportLevel'] == null ? 'draft' : _str(j, 'supportLevel');
    if (level != 'verified' && level != 'draft') {
      throw FeatureMapException('$id: supportLevel은 verified 또는 draft');
    }
    final steps = _list(
      j,
      'steps',
      minItems: 1,
    ).map((e) => StepDef._fromJson(_obj(e, '$id steps[]'), id)).toList();
    if (steps.length > 5) throw FeatureMapException('$id: 단계는 5개 이하 (D1~D5)');
    return ActionDef(
      actionId: id,
      title: _str(j, 'title', nonEmpty: true),
      description: _str(j, 'description'),
      supportLevel: level,
      steps: steps,
    );
  }

  GuideAction toGuideAction() => GuideAction(
    actionId: actionId,
    screenId: screenId,
    title: title,
    description: description,
    steps: [for (final s in steps) s.toGuideStep()],
  );
}

class StepDef {
  const StepDef({
    required this.screenId,
    required this.selector,
    required this.instruction,
    required this.result,
    this.viewId,
    this.desc,
  });

  final String screenId;
  final String selector;
  final String instruction;
  final String result;

  /// 트리에서 찾을 버튼 ID·아이콘 설명 (선택, 강민준 12/02)
  final String? viewId;
  final String? desc;

  factory StepDef._fromJson(Map<String, Object?> j, String actionId) {
    final selector = _str(j, 'selector');
    if (selector.trim().length < 2) {
      throw FeatureMapException('$actionId: 선택자 "$selector"는 2자 이상이어야 한다');
    }
    return StepDef(
      screenId: _id(j, 'screenId'),
      selector: selector,
      instruction: _str(j, 'instruction', nonEmpty: true),
      result: _str(j, 'result'),
      viewId: _strOrNull(j, 'viewId'),
      desc: _strOrNull(j, 'desc'),
    );
  }

  GuideStep toGuideStep() => GuideStep(
    screenId: screenId,
    selector: selector,
    instruction: instruction,
    result: result,
    viewId: viewId,
    desc: desc,
  );
}

/// 맵 파일이 형식이나 규칙을 어김. 읽는 코드 안에서만 쓰이고, 저장소가 잡아서 밖으로 내보내지 않는다.
class FeatureMapException implements Exception {
  const FeatureMapException(this.message);
  final String message;

  @override
  String toString() => 'FeatureMapException: $message';
}

// ── 읽기 도우미: 빠진 필드·틀린 타입이면 어디가 틀렸는지 적어 거부한다 ──

final _idPattern = RegExp(r'^[a-z0-9_]+\.[a-z0-9_]+$');

Map<String, Object?> _obj(Object? v, String where) {
  if (v is Map<String, Object?>) return v;
  throw FeatureMapException('$where: 객체가 아니다');
}

Object? _req(Map<String, Object?> j, String key) {
  if (!j.containsKey(key) || j[key] == null) {
    throw FeatureMapException('필수 필드 "$key"가 없다');
  }
  return j[key];
}

String _str(Map<String, Object?> j, String key, {bool nonEmpty = false}) {
  final v = _req(j, key);
  if (v is! String) throw FeatureMapException('"$key"는 문자열이어야 한다');
  if (nonEmpty && v.trim().isEmpty) throw FeatureMapException('"$key"가 비어 있다');
  return v;
}

String? _strOrNull(Map<String, Object?> j, String key) {
  final v = j[key];
  if (v == null) return null;
  if (v is! String) throw FeatureMapException('"$key"는 문자열 또는 null이어야 한다');
  return v;
}

int _int(Map<String, Object?> j, String key) {
  final v = _req(j, key);
  if (v is! int) throw FeatureMapException('"$key"는 정수여야 한다');
  return v;
}

/// 화면의 트리 서명 (선택). 없으면 null. 있으면 목록 3개 모두 선택이고 문자열 목록이어야 한다.
ScreenSignature? _signature(Map<String, Object?> j, String screenId) {
  final v = j['tree'];
  if (v == null) return null;
  final t = _obj(v, '$screenId tree');
  List<String> names(String key) => t[key] == null
      ? const []
      : _list(t, key).map((e) => _text(e, '$screenId tree.$key')).toList();
  final sig = ScreenSignature(
    titles: names('titles'),
    activities: names('activities'),
    viewIds: names('viewIds'),
  );
  if (sig.isEmpty) throw FeatureMapException('$screenId: tree가 비어 있다');
  return sig;
}

List<Object?> _list(Map<String, Object?> j, String key, {int minItems = 0}) {
  final v = _req(j, key);
  if (v is! List) throw FeatureMapException('"$key"는 목록이어야 한다');
  if (v.length < minItems) {
    throw FeatureMapException('"$key"는 $minItems개 이상이어야 한다');
  }
  return v;
}

String _id(Map<String, Object?> j, String key) {
  final v = _str(j, key);
  if (!_idPattern.hasMatch(v)) {
    throw FeatureMapException('"$key" 값 "$v"는 영역.이름 형식(소문자·숫자·_)이어야 한다');
  }
  return v;
}

String _text(Object? v, String where) {
  if (v is! String || v.trim().isEmpty) {
    throw FeatureMapException('$where: 빈 글자');
  }
  return v;
}
