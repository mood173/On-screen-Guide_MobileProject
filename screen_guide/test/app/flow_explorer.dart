// 흐름 전수 탐색 도구 — 시험 파일들이 같이 쓴다 (파일 이름에 _test가 없어 혼자 돌지 않는다).
// 쓰는 곳: share_paths_test.dart(4.2 5번 "확인 화면 없이 공유되는 길 0개"),
//          copy_paths_test.dart(4.2 7번 "홈으로 돌아온 뒤 복사본 0개"),
//          call_timing_test.dart(4.2 7번 호출 시점 표 — "저장은 마무리에서만"),
//          guide_paths_test.dart(4.2 6번 6-5 다른 화면의 단계), upload_paths_test.dart(6-4d 화면 올리기).
//
// 방법: 홈에서 시작해 흐름이 갈 수 있는 상태를 **모두** 찾아간다 (너비 우선 탐색).
// - 상태 = 화면 + 흐름의 몇 가지 값 (아래 key). 같은 상태는 한 번만 펼친다 → 끝이 있다.
// - 각 상태에서 지금 열린 버튼을 하나씩 다 눌러 본다 (인자가 있는 버튼은 고를 수 있는 값마다).
// - [alsoPress]에 준 버튼은 열려 있든 아니든 직접 눌러 본다 (관문이 막는지 보려고).
// - 버튼은 화면이 하는 것처럼 dispatch로만 누른다 (관문을 거치는 진짜 길).
// 흐름 객체를 복사할 수 없으므로, 상태마다 홈에서 그 상태까지의 버튼 순서를 다시 눌러 되살린다.
// 버튼을 한 번 누를 때마다 [onStep]을 불러, 시험이 저마다의 규칙을 확인한다.

import 'package:screen_guide/app/guide_flow.dart';
import 'package:screen_guide/features/analyze/data/fake_analyzer.dart';
import 'package:screen_guide/features/capture/data/fake_input.dart';
import 'package:screen_guide/features/capture/data/image_files.dart';
import 'package:screen_guide/features/capture/data/sample_images.dart';
import 'package:screen_guide/features/capture/domain/image_input.dart';
import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/features/history/data/in_memory_history_repository.dart';
import 'package:screen_guide/features/history/domain/history.dart';
import 'package:screen_guide/features/share/data/fake_sharer.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/contracts/error_code.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';

import '../support/test_flow.dart';

/// 버튼 한 번 (인자 포함)
typedef Press = (ActionId, Object?);

/// 앱 복사본 장부: 만들면(prepare) +1, 지우면(release) −1. 지금 살아 있는 복사본을 센다.
///
/// 이름은 샘플마다 하나로 고정한다. 번호를 붙이면(sg_1, sg_2 …) "다시 고르기"를 되풀이할 때마다
/// 이름이 새로 생겨 상태가 끝없이 는다. 같은 이름이 두 번 살아 있을 수 있으니 이름별 개수로 센다.
/// 파일 이름은 원래 에셋 이름 그대로다 — 가짜 분석기가 파일 이름으로 샘플을 찾는다.
class CopyLedger implements ImageFiles {
  final live = <String, int>{};

  /// 지운 순서대로 (규칙 ④가 "이 버튼에서 앞 사진을 지웠나"를 본다)
  final released = <String>[];

  int get count => live.values.fold(0, (a, b) => a + b);

  @override
  Future<String> prepare(SampleImage sample) async {
    final path = '/cache/sg/${sample.asset.split('/').last}';
    live[path] = (live[path] ?? 0) + 1;
    return path;
  }

  @override
  Future<void> release(String path) async {
    released.add(path);
    final n = live[path] ?? 0;
    if (n <= 1) {
      live.remove(path);
    } else {
      live[path] = n - 1;
    }
  }

  @override
  Future<void> clearLeftovers() async => live.clear();
}

/// 저장이 불린 횟수를 세는 기록 저장소.
/// 기록 **수**로 세면 같은 id를 다시 저장(덮어쓰기)할 때 수가 그대로라 못 본다 — 시험 시계가 멈춰 있어
/// id(저장 시각)가 늘 같기 때문이다. 실제 앱에서는 시계가 흘러 같은 안내가 두 개 기록된다 (11/27 점검에서 발견).
class CountingHistory extends InMemoryHistoryRepository {
  var saves = 0;
  @override
  Future<void> save(HistoryEntry entry) {
    saves++;
    return super.save(entry);
  }
}

/// 가짜 갤러리: [accessThen]·[useThen]을 주면 **첫 번째**는 성공하고 그다음부터 그 결과가 된다 (6-4d).
/// 늘 같은 결과만 내면 "첫 사진으로 안내를 시작하고, 올릴 때 실패"하는 길이 생기지 않는다
/// (6-4d 점검: 갤러리 "사용"이 늘 실패하면 갤러리로는 안내를 시작조차 못 해 올리는 중 E에 한 번도 안 갔다).
/// 다른 팀원 파일(fake_input.dart)은 그대로 두고 시험 쪽에서 물려받는다.
class ThenGallery extends FakeGalleryInput {
  ThenGallery({
    required super.files,
    super.access,
    super.useStatus,
    this.accessThen,
    this.useThen,
  }) : super(loadThumbnail: noThumbnail);

  final PickStatus? accessThen;
  final PickStatus? useThen;
  var accessCalls = 0;

  @override
  Future<PickStatus> requestAccess() {
    // 두 번째 권한 확인부터 바꾼다 (첫 번째 뒤에 바로 바꾸면 이어지는 목록 읽기가 비어 버린다)
    if (accessCalls++ >= 1 && accessThen != null) access = accessThen!;
    return super.requestAccess();
  }

  @override
  Future<PickedImage> use(String id) async {
    final r = await super.use(id);
    if (r.ok && useThen != null) useStatus = useThen!;
    return r;
  }
}

/// 가짜 카메라: [then]을 주면 첫 촬영은 성공하고 그다음부터 그 결과가 된다 (6-4d, [ThenGallery]와 같은 까닭).
class ThenCamera extends FakeCameraInput {
  ThenCamera({required super.files, super.status, this.then});

  final PickStatus? then;

  @override
  Future<PickedImage> takePhoto() async {
    final r = await super.takePhoto();
    if (r.ok && then != null) status = then!;
    return r;
  }
}

/// 되살린 흐름 하나와 거기 끼운 가짜들 (시험이 들여다본다)
class Run {
  Run(
    this.flow,
    this.sharer,
    this.history,
    this.copies, {
    required this.savesAtLastHome,
    required this.gallery,
    required this.camera,
  });
  final GuideFlow flow;
  final FakeSharer sharer;
  final CountingHistory history;
  final CopyLedger copies;

  /// 끼운 가짜 입력 (처음 한 번만 성공하는 조건이면 지금 어떤 결과를 낼지가 상태의 일부다)
  final ThenGallery gallery;
  final ThenCamera camera;

  /// 마지막으로 홈(H)에 있었을 때까지 저장이 불린 횟수.
  /// `history.saves`에서 이것을 빼면 "이번 안내(홈을 떠난 뒤)"에 저장한 횟수다.
  final int savesAtLastHome;

  /// 이번 안내에서 저장이 불린 횟수 (홈을 떠난 뒤부터)
  int get savesThisSession => history.saves - savesAtLastHome;
}

/// 버튼 한 번을 누른 결과
class Step {
  Step(
    this.path,
    this.run, {
    required this.sentBefore,
    required this.screenBefore,
    required this.pickedBefore,
    required this.releasedBefore,
    required this.savesBefore,
    required this.savesThisSessionBefore,
    required this.uploadingBefore,
    required this.uploadNotReceivedBefore,
  });

  /// 홈에서 이 버튼까지 누른 순서 (마지막이 방금 누른 버튼)
  final List<Press> path;

  /// 방금 누른 버튼
  ActionId get pressed => path.last.$1;

  /// 누른 뒤의 흐름
  final Run run;

  /// 누르기 직전까지 공유된 수 → `run.sharer.sent.length`와 비교하면 "이 한 번"에 보냈는지 안다
  final int sentBefore;

  /// 누르기 직전의 화면
  final ScreenId screenBefore;

  /// 누르기 직전에 흐름이 들고 있던 사진 복사본 경로 (없으면 null)
  final String? pickedBefore;

  /// 누르기 직전까지 지운 수 → `run.copies.released`에서 그 뒤가 "이 한 번"에 지운 것
  final int releasedBefore;

  /// 누르기 직전까지 저장이 불린 횟수
  final int savesBefore;

  /// 이 한 번에 저장이 불린 횟수 (덮어쓰기도 센다)
  int get savesNow => run.history.saves - savesBefore;

  /// 누르기 직전까지 이번 안내(홈을 떠난 뒤)에서 저장이 불린 횟수
  final int savesThisSessionBefore;

  /// 누르기 직전에 "화면 올리기" 중이었나 (6-4d: 올려서 맞춘 길을 센다)
  final bool uploadingBefore;

  /// 누르기 직전에 "올리기를 시작한 사진 그대로"였나 (6-4d Ⓙ: 목록에서 뒤로 단계로 가도 되는가)
  final bool uploadNotReceivedBefore;

  /// 이 한 번에 지운 복사본들
  List<String> get releasedNow => run.copies.released.sublist(releasedBefore);
}

/// 탐색 한 번의 결과 (탐색이 헛돌지 않았는지 시험이 확인한다)
class ExploreReport {
  final visited = <ScreenId>{};
  var states = 0;
}

/// 한 가지 조건(가짜 입력·분석기 설정)에서 갈 수 있는 상태를 모두 찾아간다.
/// [onStart]는 처음 홈 상태에서 한 번, [onStep]은 버튼을 누를 때마다 부른다.
Future<ExploreReport> explore({
  PickStatus galleryAccess = PickStatus.ok,
  PickStatus galleryUse = PickStatus.ok, // 갤러리 "사용"(한 장을 복사본으로)의 결과
  PickStatus cameraStatus = PickStatus.ok,
  // 처음 한 번은 성공, 그다음부터 이 결과 (6-4d: 올리는 중 E·DENY 길을 만들려고)
  PickStatus? galleryAccessThen,
  PickStatus? galleryUseThen,
  PickStatus? cameraThen,
  ErrorCode? analyzeFails,
  GuidanceRepository?
  guidance, // 기능 맵. 안 주면 데모 맵 (두 화면 기능은 two_screen_guidance.dart, 6-5)
  Set<ActionId> alsoPress = const {},
  void Function(Run start)? onStart,
  required void Function(Step step) onStep,
}) async {
  final report = ExploreReport();

  /// 새 흐름을 만들고 [path]를 처음부터 다시 누른다.
  Future<Run> replay(List<Press> path) async {
    final copies = CopyLedger();
    final sharer = FakeSharer();
    final history = CountingHistory();
    final gallery = ThenGallery(
      files: copies,
      access: galleryAccess,
      useStatus: galleryUse,
      accessThen: galleryAccessThen,
      useThen: galleryUseThen,
    );
    final camera = ThenCamera(
      files: copies,
      status: cameraStatus,
      then: cameraThen,
    );
    final f = testFlow(
      files: copies,
      sharer: sharer,
      history: history,
      gallery: gallery,
      camera: camera,
      analyzer: FakeAnalyzer(delay: Duration.zero, failWith: analyzeFails),
      guidance: guidance,
    );
    var savesAtLastHome = 0;
    for (final (id, arg) in path) {
      await f.dispatch(id, arg);
      if (f.screen == ScreenId.h) savesAtLastHome = history.saves;
    }
    return Run(
      f,
      sharer,
      history,
      copies,
      savesAtLastHome: savesAtLastHome,
      gallery: gallery,
      camera: camera,
    );
  }

  /// 지금 상태에서 눌러 볼 버튼들 (인자가 있는 버튼은 고를 수 있는 값마다)
  List<Press> pressesAt(GuideFlow f) => [
    for (final id in f.allowed)
      ...switch (id) {
        ActionId.capturePick => [for (final g in f.galleryItems) (id, g.id)],
        ActionId.guideStart => [for (final a in f.availableActions) (id, a)],
        ActionId.historyOpen ||
        ActionId.historyDelete => [for (final e in f.historyItems) (id, e.id)],
        _ => [(id, null)],
      },
    for (final id in alsoPress)
      if (!f.allowed.contains(id)) (id, null),
  ];

  /// 같은 상태를 두 번 펼치지 않기 위한 열쇠: 화면 + 공유·기록·안내에 영향을 주는 값 + 저장된 기록 수.
  /// 저장된 기록 수가 없으면 "저장 → 홈"이 처음 홈과 같은 상태로 보여 기록에서 공유하는 길을 못 찾는다
  /// (5번 점검 실험에서 발견: 기록 화면에 보내기 구멍을 내도 시험이 통과했다).
  /// 이번 안내에서 저장한 수도 넣는다. 없으면 "지난 안내에서 저장 → 새 안내로 DONE(저장 열림)"과
  /// "이번 안내에서 저장 → 공유 → 뒤로 → DONE(저장 잠김)"이 같은 상태로 보여 먼저 온 쪽만 펼친다
  /// (7-3 점검에서 발견: 기본 조건 344 → 369개, 공유 시험이 보낸 길 11 → 16번).
  /// 0·1·"2 이상"으로만 나눈다: 저장 잠금이 고장 나면 수가 끝없이 늘어 탐색이 끝나지 않으므로
  /// (2 이상이면 이미 규칙 위반이라 더 나눌 필요가 없다).
  /// 올리는 중인지와 "올리기를 시작한 사진 그대로인가"도 넣는다 (6-4d). 평소 목록(G, 뒤로 → 홈)과
  /// 올리는 중 목록(G, 뒤로 → 보던 단계)은 뒤로 가는 곳이 다른 **다른 상태**이고, 같은 샘플을 다시 받은 목록(경로 같음)과
  /// 받기 전 목록도 그렇다 — 이 값이 없으면 하나로 합쳐 먼저 온 쪽만 펼친다 (데모 기본 414 → 450, 올리는 중 목록 184 → 208번).
  /// 다만 6-4d 실험 기준으로 이 값이 있어야만 잡히는 알려진 버그는 없다 (6-4a 재점검 버그 B1은 값을 빼도 upload_paths_test의 Ⓙ가 잡는다).
  Future<String> key(Run r) async {
    final f = r.flow;
    return [
      (await r.history.list()).length,
      f.screen.name,
      f.shareConfirmed,
      f.shareDraft?.from.name,
      f.input?.name,
      f.selectedId, // 목록에서 고른 칸 (설정·대화 샘플이 다른 길로 간다)
      f.picked?.path, // 가져온 사진
      f.result?.screenId,
      f.error?.name,
      f.action?.actionId,
      f.step,
      f.openedEntry?.id,
      f.historyItems.length,
      f.deniedInput?.name,
      r.savesThisSession.clamp(0, 2),
      f.uploading,
      f.uploadNotReceived,
      // 가짜 입력이 다음에 낼 결과 (처음 한 번만 성공하는 조건에서는 같은 화면이라도 다음이 다르다)
      r.gallery.access.name,
      r.gallery.useStatus.name,
      // 권한 확인 횟수는 "두 번째부터 바꾸는" 조건에서만 다음을 바꾼다 — 다른 조건의 상태 수는 그대로 두려고
      if (r.gallery.accessThen != null) r.gallery.accessCalls.clamp(0, 1),
      r.camera.status.name,
    ].join('|');
  }

  if (onStart != null) onStart(await replay(const []));

  final seen = <String>{};
  final queue = <List<Press>>[[]];
  while (queue.isNotEmpty) {
    final path = queue.removeAt(0);
    final r = await replay(path);
    if (!seen.add(await key(r))) continue;
    report.states++;
    report.visited.add(r.flow.screen);

    for (final press in pressesAt(r.flow)) {
      // 그 상태를 새로 되살리고 버튼 하나만 더 누른다
      final g = await replay(path);
      final sentBefore = g.sharer.sent.length;
      final screenBefore = g.flow.screen;
      final pickedBefore = g.flow.picked?.path;
      final releasedBefore = g.copies.released.length;
      final savesBefore = g.history.saves;
      final savesThisSessionBefore = g.savesThisSession;
      final uploadingBefore = g.flow.uploading;
      final uploadNotReceivedBefore = g.flow.uploadNotReceived;
      await g.flow.dispatch(press.$1, press.$2);
      final next = [...path, press];
      onStep(
        Step(
          next,
          g,
          sentBefore: sentBefore,
          screenBefore: screenBefore,
          pickedBefore: pickedBefore,
          releasedBefore: releasedBefore,
          savesBefore: savesBefore,
          savesThisSessionBefore: savesThisSessionBefore,
          uploadingBefore: uploadingBefore,
          uploadNotReceivedBefore: uploadNotReceivedBefore,
        ),
      );
      if (!seen.contains(await key(g))) queue.add(next);
    }
  }
  return report;
}

/// 실패했을 때 읽기 좋게: 기능은 이름(actionId)으로
String showPath(List<Press> path) => path
    .map((p) {
      final arg = p.$2 is GuideAction ? (p.$2 as GuideAction).actionId : p.$2;
      return arg == null ? p.$1.name : '${p.$1.name}($arg)';
    })
    .join(' → ');
