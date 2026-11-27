// 흐름 전수 탐색 도구 — 시험 파일들이 같이 쓴다 (파일 이름에 _test가 없어 혼자 돌지 않는다).
// 쓰는 곳: share_paths_test.dart(4.2 5번 "확인 화면 없이 공유되는 길 0개"),
//          copy_paths_test.dart(4.2 7번 "홈으로 돌아온 뒤 복사본 0개").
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

/// 되살린 흐름 하나와 거기 끼운 가짜들 (시험이 들여다본다)
class Run {
  Run(this.flow, this.sharer, this.history, this.copies);
  final GuideFlow flow;
  final FakeSharer sharer;
  final InMemoryHistoryRepository history;
  final CopyLedger copies;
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
  ErrorCode? analyzeFails,
  Set<ActionId> alsoPress = const {},
  void Function(Run start)? onStart,
  required void Function(Step step) onStep,
}) async {
  final report = ExploreReport();

  /// 새 흐름을 만들고 [path]를 처음부터 다시 누른다.
  Future<Run> replay(List<Press> path) async {
    final copies = CopyLedger();
    final sharer = FakeSharer();
    final history = InMemoryHistoryRepository();
    final f = testFlow(
      files: copies,
      sharer: sharer,
      history: history,
      gallery: FakeGalleryInput(
        files: copies,
        access: galleryAccess,
        useStatus: galleryUse,
        loadThumbnail: noThumbnail,
      ),
      camera: FakeCameraInput(files: copies, status: cameraStatus),
      analyzer: FakeAnalyzer(delay: Duration.zero, failWith: analyzeFails),
    );
    for (final (id, arg) in path) {
      await f.dispatch(id, arg);
    }
    return Run(f, sharer, history, copies);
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
