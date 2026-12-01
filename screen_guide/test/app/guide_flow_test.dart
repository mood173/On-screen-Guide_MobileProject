import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:screen_guide/app/guide_flow.dart';
import 'package:screen_guide/features/analyze/data/fake_analyzer.dart';
import 'package:screen_guide/features/analyze/data/fake_scan_service.dart';
import 'package:screen_guide/features/analyze/domain/screen_analyzer.dart';
import 'package:screen_guide/features/capture/data/fake_input.dart';
import 'package:screen_guide/features/capture/data/image_files.dart';
import 'package:screen_guide/features/capture/data/sample_images.dart';
import 'package:screen_guide/features/guidance_map/data/demo_guidance.dart';
import 'package:screen_guide/features/capture/domain/image_input.dart';
import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/features/history/data/in_memory_history_repository.dart';
import 'package:screen_guide/features/history/domain/history.dart';
import 'package:screen_guide/features/share/data/fake_sharer.dart';
import 'package:screen_guide/features/share/domain/sharer.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/contracts/analysis.dart';
import 'package:screen_guide/shared/contracts/error_code.dart';
import 'package:screen_guide/shared/contracts/flow_state.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';
import 'package:screen_guide/shared/share_text.dart';

import '../support/test_flow.dart';
import 'two_screen_guidance.dart';

GuideFlow _flow([ScreenAnalyzer? a]) => testFlow(analyzer: a);

/// H → G → GS → GR: 갤러리를 열고, 한 칸을 고르고, 사용한다.
Future<void> _pickSample(GuideFlow f, SampleImage s) async {
  await f.dispatch(ActionId.captureGallery); // H → G
  await f.dispatch(ActionId.capturePick, s.id); // G → GS
  await f.dispatch(ActionId.captureConfirm); // GS → GR
}

Future<GuideFlow> _toResult(SampleImage s, [ScreenAnalyzer? a]) async {
  final f = _flow(a);
  await _pickSample(f, s);
  await f.dispatch(ActionId.analyzeRun); // GR → GA → RG
  return f;
}

/// 대상을 못 찾으면 숨은 구역 안내를 붙여 주는 분석기 (트리 경로 흉내, 12/02)
class _HintAnalyzer implements ScreenAnalyzer {
  static const hint = '지금 화면에는 안 보이지만 아래쪽에 「배터리」 항목이 있어요. 화면을 위로 밀어 주세요.';

  @override
  Future<AnalysisResult> analyze(AnalyzeRequest request) async {
    final r = await FakeAnalyzer(delay: Duration.zero).analyze(request);
    if (request.target == null || r.target != null || !r.ok) return r;
    return AnalysisResult(
      requestId: r.requestId,
      ok: true,
      imageWidth: r.imageWidth,
      imageHeight: r.imageHeight,
      screenId: r.screenId,
      elements: r.elements,
      pii: r.pii,
      piiEngine: r.piiEngine,
      ocrMs: r.ocrMs,
      totalMs: r.totalMs,
      hint: hint,
    );
  }
}

/// 응답을 손으로 끝내는 분석기 (취소 시험용)
class _HoldAnalyzer implements ScreenAnalyzer {
  final calls = <AnalyzeRequest>[];
  final _done = <Future<void> Function(AnalysisResult)>[];
  @override
  Future<AnalysisResult> analyze(AnalyzeRequest request) {
    calls.add(request);
    return FakeAnalyzer(delay: const Duration(milliseconds: 50))
        .analyze(request);
  }

  int get pending => _done.length;
}

class _OneActionRepo implements GuidanceRepository {
  @override
  Future<GuidanceFragment> fragment() async => DemoGuidance.fragment;
  @override
  Future<List<GuideAction>> actionsFor(String screenId) async => const [
    GuideAction(
      actionId: 'settings.battery',
      screenId: 'demo.settings',
      title: '배터리 확인',
      description: '배터리 사용량을 봐요',
      steps: [
        GuideStep(
          screenId: 'demo.settings',
          selector: '배터리',
          instruction: '배터리를 눌러주세요',
          result: '',
        ),
      ],
    ),
  ];
  @override
  Future<String> activeRevision() async => 't';
}

/// 분석기가 예외를 던지는 경우 (E-4: 흐름이 삼켜서 화면이 멈추지 않아야 한다).
class _ThrowingAnalyzer implements ScreenAnalyzer {
  @override
  Future<AnalysisResult> analyze(AnalyzeRequest request) =>
      Future.error(StateError('boom'));
}

class _RecordingFiles implements ImageFiles {
  final released = <String>[];
  var _n = 0;
  @override
  Future<String> prepare(SampleImage sample) async =>
      '/cache/sg_${++_n}/${sample.asset.split('/').last}';
  @override
  Future<void> release(String path) async => released.add(path);
  @override
  Future<void> clearLeftovers() async {}
}

/// 진짜 카메라처럼: 열려 있는 동안 또 부르면 실패(readFailed). 호출 수를 센다.
class _SlowCamera implements CameraInput {
  var calls = 0;
  var _open = false;
  @override
  Future<PickedImage> takePhoto() async {
    calls++;
    if (_open) {
      return const PickedImage.failed(PickStatus.readFailed, InputKind.camera);
    }
    _open = true;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    _open = false;
    return const PickedImage(
      status: PickStatus.ok,
      path: '/cache/sg_cam/photo.png',
      input: InputKind.camera,
    );
  }
}

/// 권한 확인이 불리는 순간을 알려 주는 가짜 갤러리 (순서 확인용)
class _WatchGallery extends FakeGalleryInput {
  _WatchGallery(ImageFiles files, {required this.onAccess})
    : super(files: files, loadThumbnail: noThumbnail);
  final void Function() onAccess;
  @override
  Future<PickStatus> requestAccess() {
    onAccess();
    return super.requestAccess();
  }
}

/// 촬영이 불리는 순간을 알려 주는 가짜 카메라 (순서 확인용)
class _WatchCamera extends FakeCameraInput {
  _WatchCamera(ImageFiles files, {required this.onTake, super.status})
    : super(files: files);
  final void Function() onTake;
  @override
  Future<PickedImage> takePhoto() {
    onTake();
    return super.takePhoto();
  }
}

/// 갤러리 "사용"·권한 확인이 시간이 걸리는 가짜. 호출 수를 센다.
class _SlowGallery extends FakeGalleryInput {
  _SlowGallery() : super(loadThumbnail: noThumbnail);
  var useCalls = 0;
  var accessCalls = 0;
  @override
  Future<PickStatus> requestAccess() async {
    accessCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    return super.requestAccess();
  }

  @override
  Future<PickedImage> use(String id) async {
    useCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    return super.use(id);
  }
}

/// 켜면 권한 확인에서 예외를 던지는 가짜 (포트가 계약을 어긴 경우, E-4).
class _ThrowingAccessGallery extends FakeGalleryInput {
  _ThrowingAccessGallery() : super(loadThumbnail: noThumbnail);
  var throwOnAccess = false;
  @override
  Future<PickStatus> requestAccess() async {
    if (throwOnAccess) throw StateError('권한 확인 실패');
    return super.requestAccess();
  }
}

void main() {
  test('갤러리 흐름: H → G → GS → GR → GA → RG → D1 → DONE', () async {
    final f = _flow();
    expect(f.screen, ScreenId.h);

    await f.dispatch(ActionId.captureGallery);
    expect(f.screen, ScreenId.g);
    expect(f.galleryItems.map((e) => e.id), ['settings', 'chat']);

    await f.dispatch(ActionId.capturePick, 'settings');
    expect(f.screen, ScreenId.gs);
    expect(f.selectedId, 'settings');

    await f.dispatch(ActionId.captureConfirm);
    expect(f.screen, ScreenId.gr);
    expect(f.state, FlowState.picked);
    expect(f.picked!.path, 'assets/samples/sample_settings.png');
    expect(f.picked!.input, InputKind.gallery);

    await f.dispatch(ActionId.analyzeRun);
    expect(f.screen, ScreenId.rg);
    expect(f.result!.screenId, 'demo.settings');
    expect(
      f.availableActions.map((a) => a.actionId),
      contains('settings.notification'),
    );

    final notif = DemoGuidance.actions.firstWhere(
      (a) => a.actionId == 'settings.notification',
    );
    await f.dispatch(ActionId.guideStart, notif);
    expect(f.screen, ScreenId.d1);
    expect(f.target!.label, '알림 설정');
    expect(f.target!.box, const Box(174, 1029, 341, 1070));

    await f.dispatch(ActionId.guideNext);
    expect(f.screen, ScreenId.done);
    expect(f.state, FlowState.done);

    await f.dispatch(ActionId.navHome);
    expect(f.screen, ScreenId.h);
    expect(f.picked, isNull);
  });

  test('2단계 기능은 D1 → D2로 넘어가며 단계마다 대상을 다시 찾는다', () async {
    final f = await _toResult(SampleImage.chat);
    expect(f.result!.screenId, 'demo.chat');
    expect(f.result!.pii, hasLength(5));

    final send = DemoGuidance.actions.firstWhere(
      (a) => a.actionId == 'chat.send',
    );
    await f.dispatch(ActionId.guideStart, send);
    expect(f.screen, ScreenId.d1);
    expect(f.target!.label, '메시지 입력');

    await f.dispatch(ActionId.guideNext);
    expect(f.screen, ScreenId.d2);
    expect(f.target!.label, '보내기');

    await f.dispatch(ActionId.navBack);
    expect(f.screen, ScreenId.d1);
  });

  test('Gate: 화면에 없는 행동은 무시한다', () async {
    final f = _flow();
    await f.dispatch(ActionId.analyzeRun); // 홈에서는 분석 불가
    expect(f.screen, ScreenId.h);
    await f.dispatch(ActionId.guideNext);
    expect(f.screen, ScreenId.h);
  });

  test('화면 식별 실패 → E(UNKNOWN_SCREEN), 분석 오류 → E(해당 코드)', () async {
    // 앵커가 맞지 않는 기능 맵으로는 식별 실패를 만들 수 없으니, 오류 분석기로 확인한다.
    final f = await _toResult(
      SampleImage.settings,
      FakeAnalyzer(delay: Duration.zero, failWith: ErrorCode.imageReadFailed),
    );
    expect(f.screen, ScreenId.e);
    expect(f.error, ErrorCode.imageReadFailed);

    await f.dispatch(ActionId.captureRetake);
    expect(f.screen, ScreenId.g);
  });

  test('분석 취소: 늦게 온 응답은 버리고 GR에 머문다', () async {
    final hold = _HoldAnalyzer();
    final f = _flow(hold);
    await _pickSample(f, SampleImage.settings);

    final running = f.dispatch(ActionId.analyzeRun);
    expect(f.screen, ScreenId.ga);
    await f.dispatch(ActionId.analyzeCancel);
    expect(f.screen, ScreenId.gr);

    await running; // 응답이 와도
    expect(f.screen, ScreenId.gr); // 결과 화면으로 넘어가지 않음
    expect(f.result, isNull);
    expect(hold.pending, 0);
  });

  // 시스템설계 3-4 "나갈 때 타이머 정지" (_onExit)
  test('분석 중 뒤로(취소) → 시간이 지나도 slow가 켜지지 않는다 (3-4 나갈 때 타이머 정지)', () async {
    final f = testFlow(
      analyzer: FakeAnalyzer(delay: const Duration(milliseconds: 80)),
      slowAfter: const Duration(milliseconds: 20),
    );
    await _pickSample(f, SampleImage.settings);
    final running = f.dispatch(ActionId.analyzeRun);
    expect(f.screen, ScreenId.ga);
    await f.dispatch(ActionId.navBack); // 분석의 뒤로 = 취소
    expect(f.screen, ScreenId.gr);

    // slowAfter(20ms)가 지나도록 기다린다
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(f.slow, isFalse, reason: '타이머가 멈췄다');
    await running;
    expect(f.screen, ScreenId.gr, reason: '늦게 온 응답은 무시');
  });

  test('3초가 넘으면 slow가 켜진다 (오류로 끊지 않음)', () async {
    final f = testFlow(
      analyzer: FakeAnalyzer(delay: const Duration(milliseconds: 80)),
      slowAfter: const Duration(milliseconds: 20),
    );
    await _pickSample(f, SampleImage.settings);
    final running = f.dispatch(ActionId.analyzeRun);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(f.slow, isTrue);
    expect(f.screen, ScreenId.ga);
    await running;
    expect(f.slow, isFalse);
    expect(f.screen, ScreenId.rg);
  });

  test('분석 요청에는 복사본 파일 경로가 들어가고, 홈으로 가면 복사본을 지운다', () async {
    final files = _RecordingFiles();
    final hold = _HoldAnalyzer();
    final f = testFlow(analyzer: hold, files: files);
    await _pickSample(f, SampleImage.chat);
    await f.dispatch(ActionId.analyzeRun);

    expect(hold.calls.single.imagePath, '/cache/sg_1/sample_chat.png');
    expect(f.result!.screenId, 'demo.chat', reason: '가짜 분석기는 파일 이름으로 샘플을 찾는다');

    // 홈 버튼은 마무리·오류 화면에만 있다 (시스템설계_최종 3-7·3-9). 안내를 끝까지 진행한 뒤 홈으로.
    expect(f.allows(ActionId.navHome), isFalse, reason: '선택 단계에서는 홈 없음');
    await f.dispatch(ActionId.guideStart, f.availableActions.first);
    for (var i = 0; i < 5 && f.screen != ScreenId.done; i++) {
      await f.dispatch(ActionId.guideNext);
    }
    expect(f.screen, ScreenId.done);

    await f.dispatch(ActionId.navHome);
    expect(files.released, ['/cache/sg_1/sample_chat.png']);
  });

  test('완료 화면에서 안내 기록 저장 → HistoryRepository에 원문 없이 저장된다', () async {
    final history = InMemoryHistoryRepository();
    final f = testFlow(history: history);
    await _pickSample(f, SampleImage.chat);
    await f.dispatch(ActionId.analyzeRun);
    final send = f.availableActions.single;
    await f.dispatch(ActionId.guideStart, send);
    await f.dispatch(ActionId.guideNext);
    await f.dispatch(ActionId.guideNext);
    expect(f.screen, ScreenId.done);

    await f.dispatch(ActionId.historySave);
    final saved = (await history.list()).single;
    expect(saved.actionId, 'chat.send');
    expect(saved.stepInstructions, hasLength(2));
    expect(saved.piiTypes, hasLength(5));
    expect(
      saved.piiTypes.join(),
      isNot(contains('010')),
      reason: '유형 이름만, 가린 값·원문 없음',
    );
    expect(saved.input, InputKind.gallery);
    expect(saved.createdAt, DateTime(2026, 11, 20, 10));
    expect(f.notice, '안내 기록에 저장했어요');
  });

  test('같은 안내를 두 번 저장해도 기록은 한 건 (E-6)', () async {
    final history = InMemoryHistoryRepository();
    final f = testFlow(history: history);
    await _pickSample(f, SampleImage.chat);
    await f.dispatch(ActionId.analyzeRun);
    await f.dispatch(ActionId.guideStart, f.availableActions.single);
    await f.dispatch(ActionId.guideNext);
    await f.dispatch(ActionId.guideNext);
    expect(f.screen, ScreenId.done);

    await f.dispatch(ActionId.historySave);
    expect(f.allows(ActionId.historySave), isFalse);
    await f.dispatch(ActionId.historySave); // 관문이 두 번째 저장을 막는다
    expect(await history.list(), hasLength(1));
  });

  test('분석기가 예외를 던져도 화면이 멈추지 않는다 (E-4)', () async {
    final f = _flow(_ThrowingAnalyzer());
    await _pickSample(f, SampleImage.settings);
    await f.dispatch(ActionId.analyzeRun);
    expect(f.notice, '문제가 생겼어요. 다시 시도해 주세요');
    expect(f.locating, isFalse);
    expect(f.screen, ScreenId.e, reason: '분석 중 예외는 오류 화면으로');
    expect(f.error, ErrorCode.analysisFailed);
  });

  test('기능 목록은 GuidanceRepository에서 온다', () async {
    final f = testFlow(guidance: _OneActionRepo());
    await _pickSample(f, SampleImage.settings);
    await f.dispatch(ActionId.analyzeRun);
    expect(f.availableActions.map((a) => a.actionId), ['settings.battery']);
  });

  // 시스템설계 3-9 기록·설정, 9장 "기록을 다시 본다 / 지운다" (협업규격 4.2 5번)
  group('기록 화면 (HISTORY)', () {
    HistoryEntry entry(String id, int hour) => HistoryEntry(
      id: id,
      actionId: 'chat.send',
      actionTitle: '메시지 보내기 $id',
      stepInstructions: const ['입력창을 누르세요', '보내기를 누르세요'],
      input: InputKind.gallery,
      createdAt: DateTime(2026, 11, 20, hour),
    );

    Future<(GuideFlow, InMemoryHistoryRepository)> withTwo() async {
      final history = InMemoryHistoryRepository();
      await history.save(entry('a', 9));
      await history.save(entry('b', 10));
      return (testFlow(history: history), history);
    }

    test('기록이 0건: 탭을 누르면 HISTORY, 목록은 비어 있다', () async {
      final f = _flow();
      await f.dispatch(ActionId.navHistory);
      expect(f.screen, ScreenId.history);
      expect(f.historyItems, isEmpty);
      expect(f.openedEntry, isNull);
    });

    test('여러 건: 최근 것부터 읽어 둔다', () async {
      final (f, _) = await withTwo();
      await f.dispatch(ActionId.navHistory);
      expect(f.historyItems.map((e) => e.id), ['b', 'a']);
    });

    test('다시 보기: 한 건을 펼치면 단계 문구가 있다, 뒤로 → 목록 → 홈', () async {
      final (f, _) = await withTwo();
      await f.dispatch(ActionId.navHistory);
      await f.dispatch(ActionId.historyOpen, 'a');
      expect(f.openedEntry?.id, 'a');
      expect(f.openedEntry?.stepInstructions, hasLength(2));

      await f.dispatch(ActionId.navBack); // 펼침 닫기
      expect(f.screen, ScreenId.history);
      expect(f.openedEntry, isNull);

      await f.dispatch(ActionId.navBack); // 목록 → 홈
      expect(f.screen, ScreenId.h);
    });

    test('지우기: 저장소에서 지우고 목록을 다시 읽는다', () async {
      final (f, history) = await withTwo();
      await f.dispatch(ActionId.navHistory);
      await f.dispatch(ActionId.historyDelete, 'b');
      expect(f.historyItems.map((e) => e.id), ['a']);
      expect(await history.get('b'), isNull);
    });

    test('펼쳐 둔 기록을 지우면 펼침이 닫힌다 / 다른 기록을 지우면 그대로', () async {
      final (f, _) = await withTwo();
      await f.dispatch(ActionId.navHistory);
      await f.dispatch(ActionId.historyOpen, 'a');
      await f.dispatch(ActionId.historyDelete, 'b');
      expect(f.openedEntry?.id, 'a', reason: '다른 기록을 지움');
      await f.dispatch(ActionId.historyDelete, 'a');
      expect(f.openedEntry, isNull, reason: '펼쳐 둔 기록을 지움');
      expect(f.historyItems, isEmpty);
    });

    test('이미 지워진 기록을 열면: 펼치지 않고 목록을 새로 읽는다', () async {
      final (f, history) = await withTwo();
      await f.dispatch(ActionId.navHistory);
      await history.delete('a'); // 화면 목록에는 아직 a가 있다
      await f.dispatch(ActionId.historyOpen, 'a');
      expect(f.openedEntry, isNull);
      expect(f.historyItems.map((e) => e.id), ['b']);
    });

    test('기록 화면을 떠나면 값을 비운다 (홈 탭)', () async {
      final (f, _) = await withTwo();
      await f.dispatch(ActionId.navHistory);
      await f.dispatch(ActionId.historyOpen, 'a');
      await f.dispatch(ActionId.navHome);
      expect(f.screen, ScreenId.h);
      expect(f.historyItems, isEmpty);
      expect(f.openedEntry, isNull);
    });

    test('기록 화면에서 열리는 버튼: 열기·지우기·공유 + 하단 탭 + 뒤로 (3-9)', () async {
      final f = _flow();
      await f.dispatch(ActionId.navHistory);
      expect(f.allowed, {
        ActionId.historyOpen,
        ActionId.historyDelete,
        ActionId.sharePrepare,
        ActionId.navHome,
        ActionId.navHistory,
        ActionId.navSettings,
        ActionId.navBack,
      });
    });
  });

  // 시스템설계 3-9 SETTINGS, 일정_현실검토 3-2 [제안] "권한 상태와 맵 revision 두 줄" (협업규격 4.2 5번)
  group('설정 화면 (SETTINGS)', () {
    test('설정 탭 → SETTINGS, 기능 맵 revision을 읽어 둔다', () async {
      final f = testFlow(guidance: _OneActionRepo()); // revision 't'
      await f.dispatch(ActionId.navSettings);
      expect(f.screen, ScreenId.settings);
      expect(f.mapRevision, 't');
    });

    test('권한 관리 → 기기 설정을 열고 설정 화면에 머문다 (권한을 요청하지 않는다)', () async {
      final cleanup = _RecordingCleanup();
      final f = testFlow(cleanup: cleanup);
      await f.dispatch(ActionId.navSettings);
      await f.dispatch(ActionId.settingsOpenPermission);
      expect(cleanup.settingsOpened, 1);
      expect(f.screen, ScreenId.settings);
    });

    test('기록 ↔ 설정 탭을 오가도 기록은 새로 읽는다', () async {
      final history = InMemoryHistoryRepository();
      final f = testFlow(history: history);
      await f.dispatch(ActionId.navSettings);
      await f.dispatch(ActionId.navHistory);
      expect(f.screen, ScreenId.history);
      expect(f.historyItems, isEmpty);

      await history.save(
        HistoryEntry(
          id: 'a',
          actionId: 'chat.send',
          actionTitle: '메시지 보내기',
          stepInstructions: const ['보내기를 누르세요'],
          input: InputKind.gallery,
          createdAt: DateTime(2026, 11, 20),
        ),
      );
      await f.dispatch(ActionId.navSettings);
      await f.dispatch(ActionId.navHistory);
      expect(f.historyItems.map((e) => e.id), ['a'], reason: '설정에 다녀오면 다시 읽음');
    });

    test('뒤로 → 홈, 떠나면 revision을 비운다', () async {
      final f = _flow();
      await f.dispatch(ActionId.navSettings);
      await f.dispatch(ActionId.navBack);
      expect(f.screen, ScreenId.h);
      expect(f.mapRevision, isNull);
    });

    test('설정 화면에서 열리는 버튼: 권한 설정·동기화 + 하단 탭 + 뒤로 (3-9)', () async {
      final f = _flow();
      await f.dispatch(ActionId.navSettings);
      expect(f.allowed, {
        ActionId.settingsOpenPermission,
        ActionId.syncToggle, // 표에는 있고 처리는 '준비 중' (일정_현실검토 3-2: 동기화 동의는 뺀다)
        ActionId.navHome,
        ActionId.navHistory,
        ActionId.navSettings,
        ActionId.navBack,
      });
    });
  });

  // 시스템설계 3-8 공유, 검토 결론 5장 (협업규격 4.2 5번). SHARE 화면·보내기는 5-5.
  group('공유 전 확인 (P)', () {
    /// chat 샘플로 안내를 끝까지 → DONE (후보 5건)
    Future<GuideFlow> toDone() async {
      final f = _flow();
      await _pickSample(f, SampleImage.chat);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, f.availableActions.single);
      await f.dispatch(ActionId.guideNext);
      await f.dispatch(ActionId.guideNext);
      expect(f.screen, ScreenId.done);
      return f;
    }

    Future<GuideFlow> toOpenedHistory({List<String> pii = const []}) async {
      final history = InMemoryHistoryRepository();
      await history.save(
        HistoryEntry(
          id: 'a',
          actionId: 'chat.send',
          actionTitle: '메시지 보내기',
          stepInstructions: const ['입력창을 누르세요', '보내기를 누르세요'],
          input: InputKind.gallery,
          createdAt: DateTime(2026, 11, 20),
          piiTypes: pii,
        ),
      );
      final f = testFlow(history: history);
      await f.dispatch(ActionId.navHistory);
      await f.dispatch(ActionId.historyOpen, 'a');
      return f;
    }

    test('DONE에서 공유하기 → P, 후보는 유형 + 가린 값', () async {
      final f = await toDone();
      await f.dispatch(ActionId.sharePrepare);
      expect(f.screen, ScreenId.p);
      final d = f.shareDraft!;
      expect(d.from, ScreenId.done);
      expect(d.steps, hasLength(2));
      expect(d.candidates, hasLength(5));
      expect(
        d.candidates.every((c) => c.masked != null),
        isTrue,
        reason: '세션에서 왔으니 가린 값이 있다',
      );
    });

    test('기록에서 공유하기 → P, 후보는 유형 이름만 (가린 값 없음, 필수)', () async {
      final f = await toOpenedHistory(pii: ['휴대전화', '이메일']);
      await f.dispatch(ActionId.sharePrepare);
      expect(f.screen, ScreenId.p);
      final d = f.shareDraft!;
      expect(d.from, ScreenId.history);
      expect(d.title, '메시지 보내기');
      expect(d.candidates.map((c) => c.type), ['휴대전화', '이메일']);
      expect(d.candidates.every((c) => c.masked == null), isTrue);
    });

    test('후보가 0건이어도 P를 거친다 (3-8 관문)', () async {
      final f = await toOpenedHistory();
      await f.dispatch(ActionId.sharePrepare);
      expect(f.screen, ScreenId.p);
      expect(f.shareDraft!.candidates, isEmpty);
    });

    test('기록을 펼치지 않고 공유하기가 오면 아무것도 하지 않는다', () async {
      final f = _flow();
      await f.dispatch(ActionId.navHistory);
      await f.dispatch(ActionId.sharePrepare);
      expect(f.screen, ScreenId.history);
      expect(f.shareDraft, isNull);
    });

    test('P에서는 보내기가 잠겨 있고, 확인했어요 → SHARE에서 열린다', () async {
      final f = await toDone();
      await f.dispatch(ActionId.sharePrepare);
      expect(f.allowed, {ActionId.shareConfirm, ActionId.navBack});
      expect(f.shareConfirmed, isFalse);

      await f.dispatch(ActionId.shareConfirm);
      expect(f.screen, ScreenId.share);
      expect(f.shareConfirmed, isTrue);
      expect(f.allowed, {
        ActionId.shareSend,
        ActionId.navBack,
      }, reason: 'SHARE에서 열리는 버튼 (3-8)');
    });

    test('뒤로: SHARE → P(확인함 유지) → DONE, 떠나면 공유 내용을 지운다', () async {
      final f = await toDone();
      await f.dispatch(ActionId.sharePrepare);
      await f.dispatch(ActionId.shareConfirm);

      await f.dispatch(ActionId.navBack);
      expect(f.screen, ScreenId.p, reason: 'SHARE → P 한 칸 (결정 ㉮)');
      expect(f.shareConfirmed, isTrue, reason: '같은 공유 단계 안');

      await f.dispatch(ActionId.navBack);
      expect(f.screen, ScreenId.done);
      expect(f.shareDraft, isNull);
      expect(f.action, isNotNull, reason: '세션은 그대로 (마무리로 돌아옴)');
    });

    test('기록에서 왔으면 P에서 뒤로 → 기록을 다시 읽고 그 기록을 펼친 채로', () async {
      final f = await toOpenedHistory();
      await f.dispatch(ActionId.sharePrepare);
      expect(f.historyItems, isEmpty, reason: '공유 단계로 넘어가며 기록 값이 비워짐');

      await f.dispatch(ActionId.navBack);
      expect(f.screen, ScreenId.history);
      expect(f.historyItems.map((e) => e.id), ['a']);
      expect(f.openedEntry?.id, 'a');
    });

    test('다시 공유하기를 누르면 "확인함"이 지워져 P를 다시 거친다', () async {
      final f = await toDone();
      await f.dispatch(ActionId.sharePrepare);
      await f.dispatch(ActionId.shareConfirm);
      await f.dispatch(ActionId.navBack); // → P
      await f.dispatch(ActionId.navBack); // → DONE

      await f.dispatch(ActionId.sharePrepare);
      expect(f.screen, ScreenId.p);
      expect(f.shareConfirmed, isFalse);
      expect(f.allows(ActionId.shareSend), isFalse);
    });
  });

  // 시스템설계 3-8 SHARE 결과, 검토 결론 5장 (협업규격 4.2 5번). 화면은 5-5c.
  group('보내기 (SHARE)', () {
    /// chat 샘플로 안내 끝 → 공유하기 → 확인했어요 → SHARE
    Future<GuideFlow> toShare(Sharer sharer) async {
      final f = testFlow(sharer: sharer);
      await _pickSample(f, SampleImage.chat);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, f.availableActions.single);
      await f.dispatch(ActionId.guideNext);
      await f.dispatch(ActionId.guideNext);
      await f.dispatch(ActionId.sharePrepare);
      await f.dispatch(ActionId.shareConfirm);
      expect(f.screen, ScreenId.share);
      return f;
    }

    test('보냄: 미리보기 글 그대로 보내고 "공유했어요", 마무리로 돌아간다', () async {
      final sharer = FakeSharer();
      final f = await toShare(sharer);
      final preview = f.shareText!;
      expect(
        preview,
        buildShareText(
          title: f.action!.title,
          steps: [for (final s in f.action!.steps) s.instruction],
        ),
      );

      await f.dispatch(ActionId.shareSend);
      expect(sharer.sent, [preview], reason: '보이는 글 = 보내는 글');
      expect(f.notice, '공유했어요');
      expect(f.screen, ScreenId.done);
      expect(f.shareDraft, isNull);
      expect(f.shareText, isNull);
    });

    test('보낸 글에 가린 값이 없다 (세션에 후보 5건이 있어도)', () async {
      final sharer = FakeSharer();
      final f = await toShare(sharer);
      final masked = [for (final p in f.result!.pii) p.masked];
      expect(masked, hasLength(5));
      await f.dispatch(ActionId.shareSend);
      for (final m in masked) {
        expect(sharer.sent.single, isNot(contains(m)));
      }
    });

    test('닫음: 문구 없이 마무리로', () async {
      final f = await toShare(FakeSharer(outcome: ShareOutcome.dismissed));
      await f.dispatch(ActionId.shareSend);
      expect(f.notice, isNull);
      expect(f.screen, ScreenId.done);
    });

    test('실패: 안내 문구 후 마무리로 (3-8)', () async {
      final f = await toShare(FakeSharer(outcome: ShareOutcome.failed));
      await f.dispatch(ActionId.shareSend);
      expect(f.notice, '공유하지 못했어요. 다시 시도해 주세요');
      expect(f.screen, ScreenId.done);
    });

    test('결과 미확인: 성공으로 단정하지 않고 사실만 안내 (E-7)', () async {
      final f = await toShare(FakeSharer(outcome: ShareOutcome.unknown));
      await f.dispatch(ActionId.shareSend);
      expect(f.notice, '공유 시트를 열었어요');
      expect(f.notice, isNot('공유했어요'));
      expect(f.screen, ScreenId.done);
    });

    test('기록에서 왔으면 보낸 뒤 기록으로 (그 기록을 펼친 채로)', () async {
      final history = InMemoryHistoryRepository();
      await history.save(
        HistoryEntry(
          id: 'a',
          actionId: 'chat.send',
          actionTitle: '메시지 보내기',
          stepInstructions: const ['보내기를 누르세요'],
          input: InputKind.gallery,
          createdAt: DateTime(2026, 11, 20),
        ),
      );
      final sharer = FakeSharer();
      final f = testFlow(history: history, sharer: sharer);
      await f.dispatch(ActionId.navHistory);
      await f.dispatch(ActionId.historyOpen, 'a');
      await f.dispatch(ActionId.sharePrepare);
      await f.dispatch(ActionId.shareConfirm);
      await f.dispatch(ActionId.shareSend);

      expect(
        sharer.sent.single,
        buildShareText(title: '메시지 보내기', steps: const ['보내기를 누르세요']),
      );
      expect(f.screen, ScreenId.history);
      expect(f.openedEntry?.id, 'a');
    });

    test('공유 시트가 떠 있는 동안 모든 버튼 잠금, 두 번 눌러도 한 번만 보낸다', () async {
      final sharer = _HoldSharer();
      final f = await toShare(sharer);
      final first = f.dispatch(ActionId.shareSend);
      expect(f.sharing, isTrue);
      expect(f.allowed, isEmpty);
      await f.dispatch(ActionId.shareSend); // 잠금이라 무시
      expect(sharer.calls, 1);

      sharer.finish(ShareOutcome.sent);
      await first;
      expect(f.sharing, isFalse);
      expect(f.screen, ScreenId.done);
    });
  });

  // 5-3a 점검: 저장소가 느릴 때 탭을 빠르게 두 번 누르면, 늦게 끝난 읽기가 마지막에 누른 화면을 덮어썼다.
  // 읽는 동안 버튼을 잠가(loadingRecords) 두 번째 탭을 무시한다 (11/14 사진 가져오기 연타 차단과 같은 방식).
  group('기록·설정 읽는 중 연타', () {
    test('설정(느림)을 누르고 바로 기록을 누르면: 두 번째는 무시, 설정 화면', () async {
      final f = testFlow(guidance: _SlowRevision());
      final first = f.dispatch(ActionId.navSettings);
      expect(f.loadingRecords, isTrue);
      expect(f.allowed, isEmpty);
      await f.dispatch(ActionId.navHistory); // 읽는 중이라 무시
      await first;
      expect(f.screen, ScreenId.settings);
      expect(f.loadingRecords, isFalse);
    });

    test('기록(느림)을 누르고 바로 설정을 누르면: 두 번째는 무시, 기록 화면', () async {
      final f = testFlow(history: _SlowHistory());
      final first = f.dispatch(ActionId.navHistory);
      await f.dispatch(ActionId.navSettings); // 읽는 중이라 무시
      await first;
      expect(f.screen, ScreenId.history);
      // 화면만 보면 잠금이 없어도 기록으로 끝난다(설정이 먼저 끝나고 늦은 기록이 덮어씀).
      // 그래서 "두 번째 탭이 아예 실행되지 않았다"를 revision으로 확인한다.
      expect(f.mapRevision, isNull, reason: '설정 탭은 무시되어 revision을 읽지 않았다');
      expect(f.allows(ActionId.navSettings), isTrue, reason: '다 읽으면 잠금이 풀린다');
    });
  });

  // 협업규격 4.2 5번 "모든 버튼 ID에 핸들러".
  // 빠진 갈래는 컴파일러가 잡는다(handle의 switch에 default 없음). 시험은 '준비 중' 목록이 실제 처리와 같은지를 본다.
  group('버튼 등록부', () {
    test('준비 중 목록은 정한 5개뿐 — 기능을 만들면 여기서도 지운다', () {
      expect(GuideFlow.notReady, {
        ActionId.syncToggle,
        ActionId.mapCheck,
        ActionId.overlayStart,
        ActionId.overlayStop,
        ActionId.overlayRescan,
      });
    });

    test('28개 모두: 준비 중 목록에 있는 것만 "준비 중" 문구가 나온다', () async {
      // 관문을 거치지 않는 handle로 누른다 → 홈에서 못 누르는 버튼(공유·기록 열기 등)도 확인된다.
      // 진짜 기능을 넣고 목록에서 안 빼거나, 목록에서 빼고 진짜 기능을 안 넣으면 여기서 실패한다.
      for (final id in ActionId.values) {
        final f = testFlow(); // 버튼마다 새 흐름 (앞 버튼이 상태를 바꾸지 않게)
        await f.handle(id);
        expect(
          f.notice == GuideFlow.notReadyNotice,
          GuideFlow.notReady.contains(id),
          reason: '$id',
        );
      }
    });
  });

  // 홈 "화면 실시간 스캔" (강민준): 접근성 ■ 수집 준비. 관문을 거치는 실제 길로 누른다.
  group('화면 실시간 스캔', () {
    test('접근성이 켜져 있으면 화면은 그대로, 버튼 누르는 법만 알린다', () async {
      final scan = FakeScanService(on: true);
      final f = testFlow(scan: scan);
      await f.dispatch(ActionId.overlaySetup);
      expect(f.screen, ScreenId.h);
      expect(f.notice, GuideFlow.scanReadyNotice);
      expect(scan.settingsOpened, 0);
    });

    test('꺼져 있으면 접근성 설정을 열고 켜 달라고 알린다', () async {
      final scan = FakeScanService(on: false);
      final f = testFlow(scan: scan);
      await f.dispatch(ActionId.overlaySetup);
      expect(f.screen, ScreenId.h);
      expect(f.notice, GuideFlow.scanOffNotice);
      expect(scan.settingsOpened, 1);
    });
  });

  test(
    '갤러리 권한 거부 → 권한 안내 화면 DENY(PERMISSION_DENIED), 다른 이미지를 고르면 앞 복사본을 지운다',
    () async {
      final denied = testFlow(
        gallery: FakeGalleryInput(
          access: PickStatus.permissionDenied,
          loadThumbnail: noThumbnail,
        ),
      );
      await denied.dispatch(ActionId.captureGallery);
      // 협업규격 3.4: 권한 거부는 오류 화면(E)이 아니라 권한 안내 화면(DENY)
      expect(denied.screen, ScreenId.deny);
      expect(denied.error, ErrorCode.permissionDenied);

      final files = _RecordingFiles();
      final f = testFlow(files: files);
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.captureRetake); // GR → G
      expect(f.screen, ScreenId.g);
      expect(files.released, ['/cache/sg_1/sample_settings.png']);
      expect(f.picked, isNull);
    },
  );

  // 협업규격 3.4 결과 → 화면 표 (4.2 4번 끝난 기준: 취소·거부·읽기 실패가 각각 맞는 화면으로)
  group('입력 결과 → 화면 (갤러리 "사용")', () {
    Future<GuideFlow> useWith(PickStatus status) async {
      final f = testFlow(
        gallery: FakeGalleryInput(
          useStatus: status,
          loadThumbnail: noThumbnail,
        ),
      );
      await f.dispatch(ActionId.captureGallery); // H → G
      await f.dispatch(ActionId.capturePick, SampleImage.settings.id); // → GS
      await f.dispatch(ActionId.captureConfirm); // use()
      return f;
    }

    test('취소 → 그 자리(GS) 유지, 오류 없음', () async {
      final f = await useWith(PickStatus.cancelled);
      expect(f.screen, ScreenId.gs);
      expect(f.error, isNull);
      expect(f.picked, isNull);
    });

    test('권한 거부 → DENY, 거부된 입력 방식 = 갤러리', () async {
      final f = await useWith(PickStatus.permissionDenied);
      expect(f.screen, ScreenId.deny);
      expect(f.state, FlowState.denied);
      expect(f.error, ErrorCode.permissionDenied);
      expect(f.deniedInput, InputKind.gallery);
    });

    test('읽기 실패 → E(IMAGE_READ_FAILED)', () async {
      final f = await useWith(PickStatus.readFailed);
      expect(f.screen, ScreenId.e);
      expect(f.error, ErrorCode.imageReadFailed);
      expect(f.deniedInput, isNull);
    });

    test('홈으로 가면 거부 기록을 지운다', () async {
      final f = await useWith(PickStatus.permissionDenied);
      await f.dispatch(ActionId.navBack); // DENY의 뒤로 → 홈 (_back 기본 갈래)
      expect(f.screen, ScreenId.h);
      expect(f.deniedInput, isNull);
    });
  });

  // 카메라 흐름 (시스템설계 3-0·3-3, 협업규격 3.4, 4.2 4번)
  group('카메라 흐름', () {
    test('H → CP → 촬영 → CR → CA → RC, 입력 방식 = 카메라', () async {
      final f = testFlow();
      await f.dispatch(ActionId.captureCamera); // 홈에서 처음: 권한 설명부터
      expect(f.screen, ScreenId.cp);
      expect(f.input, InputKind.camera);

      await f.dispatch(ActionId.captureCamera); // CP에서: 기기 카메라
      expect(f.screen, ScreenId.cr);
      expect(f.state, FlowState.picked);
      expect(f.picked!.input, InputKind.camera);

      await f.dispatch(ActionId.analyzeRun);
      expect(f.screen, ScreenId.rc, reason: '카메라 세션의 결과 장면');
      expect(f.availableActions, isNotEmpty);
    });

    Future<GuideFlow> shootWith(PickStatus status) async {
      final f = testFlow(camera: FakeCameraInput(status: status));
      await f.dispatch(ActionId.captureCamera); // → CP
      await f.dispatch(ActionId.captureCamera); // 촬영
      return f;
    }

    test('촬영 취소 → CP 그대로', () async {
      final f = await shootWith(PickStatus.cancelled);
      expect(f.screen, ScreenId.cp);
      expect(f.picked, isNull);
    });

    test('카메라 권한 거부 → DENY, 거부된 입력 방식 = 카메라', () async {
      final f = await shootWith(PickStatus.permissionDenied);
      expect(f.screen, ScreenId.deny);
      expect(f.deniedInput, InputKind.camera);
    });

    test('읽기 실패 → E(IMAGE_READ_FAILED)', () async {
      final f = await shootWith(PickStatus.readFailed);
      expect(f.screen, ScreenId.e);
      expect(f.error, ErrorCode.imageReadFailed);
    });

    test('분석 취소 → CR, 결과에서 뒤로 → CR, CR에서 뒤로 → CP', () async {
      final f = testFlow(
        analyzer: FakeAnalyzer(delay: const Duration(milliseconds: 30)),
      );
      await f.dispatch(ActionId.captureCamera);
      await f.dispatch(ActionId.captureCamera); // → CR
      final running = f.dispatch(ActionId.analyzeRun);
      expect(f.screen, ScreenId.ca);
      await f.dispatch(ActionId.analyzeCancel);
      expect(f.screen, ScreenId.cr);
      await running;

      await f.dispatch(ActionId.analyzeRun); // → RC
      expect(f.screen, ScreenId.rc);
      await f.dispatch(ActionId.navBack);
      expect(f.screen, ScreenId.cr);
      await f.dispatch(ActionId.navBack);
      expect(f.screen, ScreenId.cp);
    });

    test('CR에서 다시 찍기 → CP를 거치지 않고 바로 촬영, 앞 사진 복사본을 지운다', () async {
      final files = _RecordingFiles();
      final camera = FakeCameraInput(files: files);
      final f = testFlow(files: files, camera: camera);
      await f.dispatch(ActionId.captureCamera);
      await f.dispatch(ActionId.captureCamera); // 첫 사진
      final first = f.picked!.path;

      await f.dispatch(ActionId.captureRetake);
      expect(f.screen, ScreenId.cr);
      expect(f.picked!.path, isNot(first));
      expect(files.released, [first], reason: '협업규격 3.4: 다시 고를 때 삭제');
    });

    test('다시 찍기를 취소하면 앞 사진이 남고 CR에 머문다', () async {
      final files = _RecordingFiles();
      final camera = FakeCameraInput(files: files);
      final f = testFlow(files: files, camera: camera);
      await f.dispatch(ActionId.captureCamera);
      await f.dispatch(ActionId.captureCamera);
      final first = f.picked!.path;

      camera.status = PickStatus.cancelled;
      await f.dispatch(ActionId.captureRetake);
      expect(f.screen, ScreenId.cr);
      expect(f.picked!.path, first);
      expect(files.released, isEmpty);
    });
  });

  // 사진을 가져오는 중에는 모든 버튼 잠금 (11/14 점검에서 재현한 연타 문제)
  group('연타 차단', () {
    test('CP에서 촬영 버튼을 두 번 → 카메라는 한 번만, 오류 화면으로 가지 않는다', () async {
      final cam = _SlowCamera();
      final f = testFlow(camera: cam);
      await f.dispatch(ActionId.captureCamera); // → CP
      final seen = <ScreenId>[];
      f.addListener(() => seen.add(f.screen));

      final first = f.dispatch(ActionId.captureCamera);
      expect(f.capturing, isTrue);
      expect(f.allowed, isEmpty, reason: '가져오는 중에는 뒤로도 잠금');
      final second = f.dispatch(ActionId.captureCamera); // 연타
      await Future.wait([first, second]);

      expect(cam.calls, 1);
      expect(seen, isNot(contains(ScreenId.e)));
      expect(f.screen, ScreenId.cr);
      expect(f.capturing, isFalse, reason: '끝나면 잠금이 풀린다');
    });

    test('갤러리 "선택한 이미지 사용"을 두 번 → 한 번만 가져온다 (복사본이 하나 더 남지 않음)', () async {
      final gallery = _SlowGallery();
      final f = testFlow(gallery: gallery);
      await f.dispatch(ActionId.captureGallery);
      await f.dispatch(ActionId.capturePick, SampleImage.settings.id);

      final first = f.dispatch(ActionId.captureConfirm);
      final second = f.dispatch(ActionId.captureConfirm); // 연타
      await Future.wait([first, second]);

      expect(gallery.useCalls, 1);
      expect(f.screen, ScreenId.gr);
    });

    test('홈에서 갤러리 버튼을 두 번 → 권한 확인은 한 번만 (누르자마자 잠금)', () async {
      final gallery = _SlowGallery();
      final f = testFlow(gallery: gallery);

      final first = f.dispatch(ActionId.captureGallery);
      expect(f.capturing, isTrue, reason: '기다리기 전에 잠가야 연타가 들어오지 않는다');
      final second = f.dispatch(ActionId.captureGallery); // 연타
      await Future.wait([first, second]);

      expect(gallery.accessCalls, 1);
      expect(f.screen, ScreenId.g);
    });

    test('실패로 끝나도 잠금이 풀린다', () async {
      final f = testFlow(
        camera: FakeCameraInput(status: PickStatus.permissionDenied),
      );
      await f.dispatch(ActionId.captureCamera);
      await f.dispatch(ActionId.captureCamera); // → DENY
      expect(f.screen, ScreenId.deny);
      expect(f.capturing, isFalse);
      expect(f.allows(ActionId.captureGallery), isTrue);
    });
  });

  // 권한 안내 화면 DENY의 버튼 (시스템설계 3-9, 협업규격 3.5)
  group('권한 안내 DENY', () {
    test('설정 열기 → 기기 설정을 열고 DENY에 머문다', () async {
      final cleanup = _RecordingCleanup();
      final f = testFlow(
        cleanup: cleanup,
        camera: FakeCameraInput(status: PickStatus.permissionDenied),
      );
      await f.dispatch(ActionId.captureCamera);
      await f.dispatch(ActionId.captureCamera); // → DENY
      await f.dispatch(ActionId.settingsOpenPermission);
      expect(cleanup.settingsOpened, 1);
      expect(f.screen, ScreenId.deny);
    });

    test('카메라 거부 → "갤러리에서 선택"(captureGallery) → 갤러리 목록', () async {
      final f = testFlow(
        camera: FakeCameraInput(status: PickStatus.permissionDenied),
      );
      await f.dispatch(ActionId.captureCamera);
      await f.dispatch(ActionId.captureCamera); // → DENY
      await f.dispatch(ActionId.captureGallery);
      expect(f.screen, ScreenId.g);
      expect(f.input, InputKind.gallery);
    });

    test('갤러리 거부 → 설정에서 허용 → "다시 시도"(captureGallery) → 갤러리 목록', () async {
      final gallery = FakeGalleryInput(
        access: PickStatus.permissionDenied,
        loadThumbnail: noThumbnail,
      );
      final f = testFlow(gallery: gallery);
      await f.dispatch(ActionId.captureGallery);
      expect(f.screen, ScreenId.deny);

      gallery.access = PickStatus.ok; // 사용자가 기기 설정에서 허용하고 돌아옴
      await f.dispatch(ActionId.captureGallery);
      expect(f.screen, ScreenId.g);
    });
  });

  // 준비 단계(앱 시작)의 청소·맵 갱신 시험은 call_timing_test.dart (협업규격 3.4 호출 시점 표)

  test('관문: 홈 탭은 화면 이동 ID, 결과 화면에서는 저장·공유를 열지 않는다', () async {
    final f = _flow();
    expect(f.allows(ActionId.navHistory), isTrue);
    expect(f.allows(ActionId.navSettings), isTrue);
    expect(
      f.allows(ActionId.historyOpen),
      isFalse,
      reason: '기록 한 건 열기는 기록 화면에서',
    );
    expect(f.allows(ActionId.settingsOpenPermission), isFalse);

    await _pickSample(f, SampleImage.settings);
    await f.dispatch(ActionId.analyzeRun);
    expect(f.screen, ScreenId.rg);
    expect(f.allows(ActionId.sharePrepare), isFalse, reason: 'X1');
    expect(f.allows(ActionId.historySave), isFalse, reason: 'X1');
    expect(f.allows(ActionId.captureRetake), isTrue);
  });

  test('진행 칸: 입력 1 → 선택 3, 분석에서 실패하면 오류 화면은 2에 멈춘다 (4-1, 3-9)', () async {
    final f = _flow();
    expect(f.progress, isNull, reason: '홈은 진행 표시 없음');
    await _pickSample(f, SampleImage.settings);
    expect(f.progress, 1);
    await f.dispatch(ActionId.analyzeRun);
    expect(f.progress, 3);

    final failed = await _toResult(
      SampleImage.settings,
      FakeAnalyzer(delay: Duration.zero, failWith: ErrorCode.analysisFailed),
    );
    expect(failed.screen, ScreenId.e);
    expect(failed.progress, 2, reason: '분석에서 실패');

    await failed.dispatch(ActionId.navHome);
    expect(failed.progress, isNull, reason: '홈으로 가면 실패 단계도 지운다');
  });

  test('복구: 갤러리 세션의 오류 화면은 다시 고르기로 목록에 돌아간다', () async {
    final f = await _toResult(
      SampleImage.settings,
      FakeAnalyzer(delay: Duration.zero, failWith: ErrorCode.analysisFailed),
    );
    expect(f.screen, ScreenId.e);
    expect(f.input, InputKind.gallery);
    expect(f.allows(ActionId.overlayRescan), isFalse);
    await f.dispatch(ActionId.captureRetake);
    expect(f.screen, ScreenId.g);
  });

  // 4.2 6번 6-2: 다른 화면의 단계는 오류가 아니라 글 안내 카드 (검토 결론 4-2 2번 표, 협업규격 3.4)
  group('다른 화면의 단계', () {
    /// 설정 사진으로 두 화면 기능을 시작해 1단계에 선 흐름과, 분석 요청 기록
    Future<(GuideFlow, _CountingAnalyzer)> atStep1() async {
      final analyzer = _CountingAnalyzer();
      final f = testFlow(
        analyzer: analyzer,
        guidance: const TwoScreenGuidance(),
      );
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, twoScreenAction);
      return (f, analyzer);
    }

    test('1단계(사진과 같은 화면): 사진에서 대상을 찾아 테두리', () async {
      final (f, _) = await atStep1();
      expect(f.screen, ScreenId.d1);
      expect(f.stepOnOtherScreen, isFalse);
      expect(f.target, isNotNull);
    });

    test('2단계(다른 화면): 분석하지 않고 글 안내 카드, 오류로 가지 않는다', () async {
      final (f, analyzer) = await atStep1();
      final before = analyzer.calls;
      await f.dispatch(ActionId.guideNext);
      expect(f.screen, ScreenId.d2);
      expect(f.stepOnOtherScreen, isTrue);
      expect(analyzer.calls, before, reason: '다른 화면의 대상은 이 사진에 없다 — 찾지 않는다');
      expect(f.target, isNull);
      expect(f.locating, isFalse);
      expect(f.error, isNull);
      expect(
        f.allowed,
        containsAll([
          ActionId.guideNext,
          ActionId.guidePrev,
          ActionId.guideMismatch,
        ]),
      );
    });

    test('두 화면에 걸친 기능을 끝까지: 2단계 카드에서 다음 → 완료', () async {
      final (f, _) = await atStep1();
      await f.dispatch(ActionId.guideNext);
      await f.dispatch(ActionId.guideNext);
      expect(f.screen, ScreenId.done);
    });

    test('2단계 카드에서 이전 → 1단계로 돌아가 다시 테두리', () async {
      final (f, _) = await atStep1();
      await f.dispatch(ActionId.guideNext);
      await f.dispatch(ActionId.guidePrev);
      expect(f.screen, ScreenId.d1);
      expect(f.stepOnOtherScreen, isFalse);
      expect(f.target, isNotNull);
    });

    test('같은 화면인데 대상이 없으면 지금처럼 오류 E(NO_TARGET)', () async {
      final f = testFlow(guidance: const _MissingTargetRepo());
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, f.availableActions.single);
      expect(f.screen, ScreenId.e);
      expect(f.error, ErrorCode.noTarget);
    });

    test('대상이 사진에 없어도 숨은 구역 안내가 오면 오류 대신 단계 카드에 덧붙인다 (12/02)', () async {
      final f = testFlow(guidance: const _MissingTargetRepo(), analyzer: _HintAnalyzer());
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      final action = f.availableActions.single;
      await f.dispatch(ActionId.guideStart, action);
      expect(f.screen, ScreenId.d1);
      expect(f.error, isNull);
      expect(f.target, isNull, reason: '사진에는 없으니 테두리는 없다');
      expect(f.currentStep!.instruction, action.steps.first.instruction);
      expect(f.currentStep!.result, '${_HintAnalyzer.hint}\n${action.steps.first.result}');
      expect(f.allowed, contains(ActionId.guideNext));

      await f.handle(ActionId.navHome); // 단계 화면에는 홈 버튼이 없어 관문을 거치지 않고 누른다
      expect(f.stepHint, isNull, reason: '새 세션에는 남지 않는다');
    });

    test('다음 단계를 찾는 중에 뒤로 → 카드에 머문다 (늦게 온 응답은 버린다)', () async {
      // 설정 → 대화(카드) → 설정(대상 없음). 3단계를 찾는 중에 뒤로 가 2단계 카드에 서면,
      // 3단계 응답(NO_TARGET)이 늦게 와도 카드를 덮어 오류로 끌고 가지 않아야 한다 (6-2 점검에서 찾은 버그).
      final f = testFlow(
        guidance: const TwoScreenGuidance(),
        analyzer: FakeAnalyzer(delay: const Duration(milliseconds: 50)),
      );
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, roundTripAction);
      await f.dispatch(ActionId.guideNext); // 2단계 카드
      final finding = f.dispatch(ActionId.guideNext); // 3단계 찾는 중
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(f.locating, isTrue);
      await f.dispatch(ActionId.navBack); // 찾는 중에도 뒤로는 열려 있다
      expect(f.screen, ScreenId.d2);
      await finding; // 3단계 응답이 늦게 온다
      expect(f.screen, ScreenId.d2, reason: '늦은 응답이 오류 화면으로 끌고 가지 않는다');
      expect(f.error, isNull);
      expect(f.target, isNull, reason: '카드에 3단계 테두리가 남지 않는다');
      expect(f.locating, isFalse);
    });
  });

  // 시스템설계 3-6 "대상을 찾는 중에는 셋 다 잠근다". 찾는 중에 뒤로 가 다시 찾기 시작하면,
  // 버린 옛 요청이 끝나도 새 요청 동안 잠금이 남아야 한다 (6-2 점검에서 찾음 — 6번 전부터 있던 버그).
  group('찾는 중 잠금: 버린 요청이 끝나도 풀리지 않는다', () {
    final slow = FakeAnalyzer(delay: const Duration(milliseconds: 50));

    test('한 화면 기능: 2단계 찾는 중 뒤로 → 1단계 다시 찾는 중', () async {
      final f = testFlow(analyzer: slow);
      await _pickSample(f, SampleImage.chat);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, f.availableActions.single);
      final old = f.dispatch(ActionId.guideNext); // 2단계 찾는 중 (요청 1)
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final now = f.dispatch(ActionId.navBack); // 1단계 다시 찾는 중 (요청 2, 요청 1은 버림)
      await Future<void>.delayed(
        const Duration(milliseconds: 45),
      ); // 요청 1은 끝, 요청 2는 아직
      expect(f.locating, isTrue);
      expect(f.allows(ActionId.guideNext), isFalse);
      await Future.wait([old, now]);
      expect(f.locating, isFalse, reason: '새 요청이 끝나면 풀린다');
      expect(f.screen, ScreenId.d1);
    });

    test('화면 왕복: 3단계 찾는 중 뒤로(카드) → 다시 다음 → 3단계 다시 찾는 중', () async {
      final f = testFlow(guidance: const TwoScreenGuidance(), analyzer: slow);
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, roundTripAction);
      await f.dispatch(ActionId.guideNext); // 2단계 카드
      final old = f.dispatch(ActionId.guideNext); // 3단계 찾는 중 (요청 1)
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await f.dispatch(ActionId.navBack); // 2단계 카드 (요청 1 버림)
      final now = f.dispatch(ActionId.guideNext); // 3단계 다시 찾는 중 (요청 2)
      await Future<void>.delayed(const Duration(milliseconds: 45));
      expect(f.locating, isTrue);
      expect(f.allows(ActionId.guidePrev), isFalse);
      await Future.wait([old, now]);
      expect(
        f.error,
        ErrorCode.noTarget,
        reason: '요청 2의 결과(3단계 대상 없음)는 그대로 반영된다',
      );
    });
  });

  // 4.2 6번 6-4a: 화면 올리기 시작·취소·뒤로 (검토 결론 4-2 3번, 시스템설계 3-6). 맞추기는 6-4b.
  group('화면 올리기: 시작·취소·뒤로', () {
    /// 두 화면 기능의 2단계 카드에 선 흐름 (갤러리 세션)
    Future<(GuideFlow, _RecordingFiles)> galleryAtCard() async {
      final files = _RecordingFiles();
      final f = testFlow(files: files, guidance: const TwoScreenGuidance());
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, twoScreenAction);
      await f.dispatch(ActionId.guideNext);
      expect(f.stepOnOtherScreen, isTrue);
      return (f, files);
    }

    /// 카메라로 찍은 설정 화면으로 두 화면 기능 1단계에 선 흐름 (카메라 세션)
    Future<(GuideFlow, _RecordingFiles, FakeCameraInput)>
    cameraAtStep1() async {
      final files = _RecordingFiles();
      final camera = FakeCameraInput(files: files);
      final f = testFlow(
        files: files,
        camera: camera,
        guidance: const TwoScreenGuidance(),
      );
      await f.dispatch(ActionId.captureCamera); // → CP
      await f.dispatch(ActionId.captureCamera); // → CR
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, twoScreenAction);
      expect(f.screen, ScreenId.d1);
      return (f, files, camera);
    }

    test('갤러리 세션: 올리기 → 목록(G), 기능·단계·앞 사진은 그대로', () async {
      final (f, files) = await galleryAtCard();
      final before = f.picked!.path;
      await f.dispatch(ActionId.guideMismatch);
      expect(f.screen, ScreenId.g);
      expect(f.uploading, isTrue);
      expect(f.action?.actionId, twoScreenAction.actionId);
      expect(f.step, 1);
      expect(f.picked?.path, before, reason: '앞 사진은 새 사진을 "사용"할 때 지운다');
      expect(files.released, isEmpty);
    });

    test('카메라 세션: 올리기 → 권한 설명 없이 바로 촬영 → 찍은 사진(CR), 앞 사진은 받은 뒤 지움', () async {
      final (f, files, _) = await cameraAtStep1();
      final before = f.picked!.path;
      await f.dispatch(ActionId.guideMismatch);
      expect(f.screen, ScreenId.cr);
      expect(f.uploading, isTrue);
      expect(files.released, [before]);
      expect(f.action?.actionId, twoScreenAction.actionId);
    });

    test('카메라를 닫으면(취소) 보던 단계 그대로, 올리는 중은 꺼진다', () async {
      final (f, files, camera) = await cameraAtStep1();
      camera.status = PickStatus.cancelled;
      await f.dispatch(ActionId.guideMismatch);
      expect(f.screen, ScreenId.d1);
      expect(f.uploading, isFalse);
      expect(files.released, isEmpty);
      expect(f.target, isNotNull, reason: '앞 사진의 테두리 그대로');
    });

    test('받기 전 목록(G)에서 뒤로 → 보던 단계로, 올리는 중은 꺼진다 (㉡)', () async {
      final (f, _) = await galleryAtCard();
      await f.dispatch(ActionId.guideMismatch);
      await f.dispatch(ActionId.navBack);
      expect(f.screen, ScreenId.d2);
      expect(f.stepOnOtherScreen, isTrue, reason: '앞 사진·분석 결과 그대로라 다시 카드');
      expect(f.uploading, isFalse);
    });

    test('받은 뒤(GR)에서 뒤로 → 한 칸씩(GS), 올리는 중은 그대로', () async {
      final (f, files) = await galleryAtCard();
      final before = f.picked!.path;
      await f.dispatch(ActionId.guideMismatch);
      await f.dispatch(ActionId.capturePick, SampleImage.chat.id);
      await f.dispatch(ActionId.captureConfirm); // 새 사진 받음 → 앞 사진 지움
      expect(files.released, [before]);
      await f.dispatch(ActionId.navBack);
      expect(f.screen, ScreenId.gs);
      expect(f.uploading, isTrue);
    });

    test(
      '올리다 "사용" 실패(E) → 갤러리 → 뒤로: 앞 사진이 없으니 단계가 아니라 홈으로 (6-4a 점검에서 찾은 버그)',
      () async {
        final gallery = FakeGalleryInput(loadThumbnail: noThumbnail);
        final f = testFlow(
          gallery: gallery,
          guidance: const TwoScreenGuidance(),
        );
        await _pickSample(f, SampleImage.settings);
        await f.dispatch(ActionId.analyzeRun);
        await f.dispatch(ActionId.guideStart, twoScreenAction); // 1단계 (같은 화면)
        await f.dispatch(ActionId.guideMismatch); // 목록
        gallery.useStatus = PickStatus.readFailed;
        await f.dispatch(ActionId.capturePick, SampleImage.chat.id);
        await f.dispatch(ActionId.captureConfirm); // 앞 사진을 지운 뒤 가져오기 실패 → E
        expect(f.screen, ScreenId.e);
        expect(f.picked, isNull);
        expect(f.result, isNull, reason: '사진을 놓으면 그 사진의 결과도 놓는다');
        gallery.useStatus = PickStatus.ok;
        await f.dispatch(ActionId.captureGallery); // E → 목록
        await f.dispatch(ActionId.navBack);
        expect(f.screen, ScreenId.h, reason: '사진 없는 단계 화면으로 가지 않는다');
        expect(f.notice, isNull, reason: '흐름이 오류를 내지 않는다');
        expect(f.uploading, isFalse);
      },
    );

    test('홈으로 가면 올리는 중은 꺼진다', () async {
      final (f, _) = await galleryAtCard();
      await f.dispatch(ActionId.guideMismatch);
      await f.dispatch(ActionId.capturePick, SampleImage.chat.id);
      await f.dispatch(ActionId.captureConfirm);
      await f.dispatch(ActionId.navBack); // GS
      await f.dispatch(ActionId.navBack); // G
      await f.dispatch(ActionId.navBack); // 새 사진을 받은 뒤라 단계로 못 돌아감 → 홈
      expect(f.screen, ScreenId.h);
      expect(f.uploading, isFalse);
    });

    test(
      '새 사진을 분석한 뒤(RG) 뒤로 ×3 → G → 뒤로: 맞추기 없이 단계로 가지 않고 홈으로 (6-4a 재점검에서 찾은 버그)',
      () async {
        // 6-4b부터 맞는 사진은 단계로 가므로, 이 기능에 없는 화면(③)으로 결과 화면에 선다:
        // 채팅 기능을 하다가 설정 화면을 올린다
        final f = _flow();
        await _pickSample(f, SampleImage.chat);
        await f.dispatch(ActionId.analyzeRun);
        await f.dispatch(ActionId.guideStart, f.availableActions.first);
        await f.dispatch(ActionId.guideMismatch);
        await f.dispatch(ActionId.capturePick, SampleImage.settings.id);
        await f.dispatch(ActionId.captureConfirm);
        await f.dispatch(ActionId.analyzeRun);
        expect(f.screen, ScreenId.rg);
        expect(
          f.result,
          isNotNull,
          reason: '새 사진의 결과 — "결과가 있다"로는 받기 전인지 알 수 없다',
        );
        await f.dispatch(ActionId.navBack); // GR
        await f.dispatch(ActionId.navBack); // GS
        await f.dispatch(ActionId.navBack); // G
        expect(f.screen, ScreenId.g);
        await f.dispatch(ActionId.navBack);
        expect(f.screen, ScreenId.h, reason: '새 사진은 맞추기를 거쳐야 단계로 간다');
        expect(f.uploading, isFalse);
      },
    );

    // "새 사진의 결과에서 기능을 고르면 올리기는 끝"은 6-4b부터 '올린 사진 맞추기' 묶음의
    // "③ 뒤 [기능 다시 고르기]" 시험이 본다 (결과 화면에 서는 길이 ③ 하나뿐이라 같은 시험이 됨).

    test('올리기 중 입력 쪽 예외: 단계 화면에 그대로, 올리는 중은 켜진 채 남지 않는다', () async {
      final gallery = _ThrowingAccessGallery();
      final f = testFlow(gallery: gallery, guidance: const TwoScreenGuidance());
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, twoScreenAction);
      gallery.throwOnAccess = true;
      await f.dispatch(ActionId.guideMismatch);
      expect(f.screen, ScreenId.d1);
      expect(f.notice, isNotNull, reason: '예외는 dispatch가 받아 문구로');
      expect(f.uploading, isFalse);
    });
  });

  // 4.2 6번 6-4b: 올린 사진을 고른 기능의 단계에 맞춘다 (검토 결론 4-2 3번 ①②③, 시스템설계 3-6).
  // 맞추기 함수 자체의 규칙은 test/shared/step_match_test.dart가 본다. 여기서는 흐름이 그 결과대로 가는지.
  group('올린 사진 맞추기', () {
    /// 두 화면 기능(1단계 설정 → 2단계 채팅)을 설정 사진으로 시작한 흐름. [toCard]면 2단계 카드까지.
    Future<GuideFlow> started({
      required bool toCard,
      ScreenAnalyzer? analyzer,
    }) async {
      final f = testFlow(
        guidance: const TwoScreenGuidance(),
        analyzer: analyzer,
      );
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, twoScreenAction);
      if (toCard) await f.dispatch(ActionId.guideNext);
      return f;
    }

    /// 올리기 → 목록에서 [s] 고르기 → 사용 → 분석
    Future<void> upload(GuideFlow f, SampleImage s) async {
      await f.dispatch(ActionId.guideMismatch);
      await f.dispatch(ActionId.capturePick, s.id);
      await f.dispatch(ActionId.captureConfirm);
      await f.dispatch(ActionId.analyzeRun);
    }

    test('① 2단계 카드에서 채팅 화면을 올리면: 결과 화면 없이 2단계, 테두리', () async {
      final f = await started(toCard: true);
      final seen = <ScreenId>[];
      f.addListener(() => seen.add(f.screen));
      await upload(f, SampleImage.chat);
      expect(f.screen, ScreenId.d2);
      expect(f.step, 1);
      expect(f.stepOnOtherScreen, isFalse, reason: '이제 사진과 단계의 화면이 같다');
      expect(f.target, isNotNull, reason: '그 단계의 대상에 테두리 (시스템설계 3-6)');
      expect(f.uploading, isFalse, reason: '맞췄으니 올리기는 끝');
      expect(f.action?.actionId, twoScreenAction.actionId);
      expect(seen, isNot(contains(ScreenId.rg)), reason: '맞으면 선택 단계를 건너뛴다');
    });

    test('① 앞으로: 1단계에서 채팅 화면을 올리면 2단계로', () async {
      final f = await started(toCard: false);
      await upload(f, SampleImage.chat);
      expect(f.screen, ScreenId.d2);
      expect(f.target, isNotNull);
    });

    test('② 뒤로: 2단계 카드에서 설정 화면을 올리면 1단계로', () async {
      final f = await started(toCard: true);
      await upload(f, SampleImage.settings);
      expect(f.screen, ScreenId.d1);
      expect(f.step, 0);
      expect(f.target, isNotNull);
      expect(f.uploading, isFalse);
    });

    test('① 지금 단계부터 찾는다: 왕복 기능 2단계에서 설정 화면 → 1단계가 아니라 3단계', () async {
      // 왕복 기능: 1 설정 → 2 채팅 → 3 설정(화면에 없는 글자라 테두리를 못 찾음)
      final f = testFlow(guidance: const TwoScreenGuidance());
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, roundTripAction);
      await f.dispatch(ActionId.guideNext); // 2단계 카드
      await upload(f, SampleImage.settings);
      expect(f.step, 2, reason: '① 지금 단계(2) 뒤의 첫 설정 단계 = 3단계');
      expect(f.screen, ScreenId.e, reason: '3단계 대상이 화면에 없어 NO_TARGET');
      expect(f.error, ErrorCode.noTarget);
    });

    test('③ 이 기능의 화면이 아님: 결과 화면 + 안내, 기능·단계·올리기는 그대로', () async {
      // 채팅 화면만 쓰는 기능을 하다가 설정 화면을 올린다
      final f = _flow();
      await _pickSample(f, SampleImage.chat);
      await f.dispatch(ActionId.analyzeRun);
      final chatSend = f.availableActions.firstWhere(
        (a) => a.actionId == 'chat.send',
      );
      await f.dispatch(ActionId.guideStart, chatSend);
      await upload(f, SampleImage.settings);
      expect(f.screen, ScreenId.rg);
      expect(f.notThisFeature, isTrue);
      expect(f.uploading, isTrue, reason: '[다시 올리기]로 같은 기능에 다시 맞출 수 있게');
      expect(f.action?.actionId, 'chat.send');
      expect(f.step, 0);
      expect(f.availableActions.map((a) => a.screenId).toSet(), {
        'demo.settings',
      }, reason: '[기능 다시 고르기]는 올린 화면의 기능 목록');

      // [다시 올리기] → 목록 → 채팅 화면 → 이번엔 맞는다
      await f.dispatch(ActionId.captureRetake);
      expect(f.screen, ScreenId.g);
      expect(f.uploading, isTrue);
      await f.dispatch(ActionId.capturePick, SampleImage.chat.id);
      await f.dispatch(ActionId.captureConfirm);
      await f.dispatch(ActionId.analyzeRun);
      expect(f.screen, ScreenId.d1);
      expect(f.action?.actionId, 'chat.send');
      expect(f.target, isNotNull);
      expect(f.uploading, isFalse);
    });

    test('③ 뒤 [기능 다시 고르기]: 새 기능을 처음부터, 안내 칸은 사라진다', () async {
      final f = _flow();
      await _pickSample(f, SampleImage.chat);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, f.availableActions.first);
      await upload(f, SampleImage.settings);
      expect(f.notThisFeature, isTrue);
      await f.dispatch(ActionId.guideStart, f.availableActions.first);
      expect(f.screen, ScreenId.d1);
      expect(f.action?.screenId, 'demo.settings');
      expect(f.uploading, isFalse);
      expect(f.notThisFeature, isFalse);
    });

    test('평소(올리기 아님) 결과 화면에는 안내가 없다', () async {
      final f = await _toResult(SampleImage.settings);
      expect(f.screen, ScreenId.rg);
      expect(f.notThisFeature, isFalse);
    });

    test('화면을 모름(UNKNOWN_SCREEN) → E, 거기서 다시 올리면 이어서 맞춘다', () async {
      final analyzer = _UnknownOnceAnalyzer();
      final f = await started(toCard: true, analyzer: analyzer);
      analyzer.unknownNext = true;
      await upload(f, SampleImage.chat);
      expect(f.screen, ScreenId.e);
      expect(f.error, ErrorCode.unknownScreen);
      expect(f.uploading, isTrue);
      await f.dispatch(ActionId.captureGallery); // E → 목록 (앞 복사본은 이때 지움)
      await f.dispatch(ActionId.capturePick, SampleImage.chat.id);
      await f.dispatch(ActionId.captureConfirm);
      await f.dispatch(ActionId.analyzeRun);
      expect(f.screen, ScreenId.d2);
      expect(f.step, 1);
      expect(f.target, isNotNull);
      expect(f.error, isNull);
      expect(f.uploading, isFalse);
    });

    test('카메라 세션: 찍은 사진(CR) → 분석 → 맞는 단계로', () async {
      final camera = FakeCameraInput();
      final f = testFlow(camera: camera, guidance: const TwoScreenGuidance());
      await f.dispatch(ActionId.captureCamera); // CP
      await f.dispatch(ActionId.captureCamera); // CR (설정)
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, twoScreenAction);
      await f.dispatch(ActionId.guideNext); // 2단계 카드
      camera.sample = SampleImage.chat;
      await f.dispatch(ActionId.guideMismatch); // 바로 촬영 → CR
      expect(f.screen, ScreenId.cr);
      await f.dispatch(ActionId.analyzeRun);
      expect(f.screen, ScreenId.d2);
      expect(f.target, isNotNull);
      expect(f.uploading, isFalse);
    });

    test('올린 사진 분석을 취소하면 확인 장면(GR), 늦게 온 응답으로 단계에 가지 않는다', () async {
      final f = await started(
        toCard: true,
        analyzer: FakeAnalyzer(delay: const Duration(milliseconds: 50)),
      );
      await f.dispatch(ActionId.guideMismatch);
      await f.dispatch(ActionId.capturePick, SampleImage.chat.id);
      await f.dispatch(ActionId.captureConfirm);
      final run = f.dispatch(ActionId.analyzeRun);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await f.dispatch(ActionId.analyzeCancel);
      await run;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(f.screen, ScreenId.gr);
      expect(f.uploading, isTrue, reason: '다시 분석하면 그때 맞춘다');
      await f.dispatch(ActionId.analyzeRun);
      expect(f.screen, ScreenId.d2);
    });

    test('맞춘 뒤 1단계에서 뒤로 → 새 사진의 결과 화면, 안내 칸 없음', () async {
      final f = await started(toCard: true);
      await upload(f, SampleImage.settings); // ② → 1단계
      expect(f.screen, ScreenId.d1);
      await f.dispatch(ActionId.navBack);
      expect(f.screen, ScreenId.rg);
      expect(f.notThisFeature, isFalse, reason: '올리기는 맞출 때 끝났다');
    });

    // 분석은 끝났는데 기능 목록(actionsFor)을 읽는 사이 취소한 경우 (E-5).
    // _analyzeFirst의 "분석 단계가 아니면 멈춤" 줄이 막는다. 6-4b부터는 이 줄이 맞추기보다 앞에 있어야
    // 취소했는데 단계 화면으로 끌려가지 않는다 (6-4b 점검: 이 줄을 지워도 시험이 다 통과했음).
    test('평소: 기능 목록을 읽는 사이 취소하면 확인 장면(GR)에 그대로 (E-5)', () async {
      final repo = _HoldActionsRepo();
      final f = testFlow(guidance: repo);
      await _pickSample(f, SampleImage.settings);
      repo.holdNext();
      final run = f.dispatch(ActionId.analyzeRun);
      await repo.waiting; // 분석은 끝났고 목록을 기다리는 중
      expect(f.screen, ScreenId.ga);
      await f.dispatch(ActionId.analyzeCancel);
      repo.release();
      await run;
      expect(f.screen, ScreenId.gr, reason: '취소했으니 결과 화면으로 끌고 가지 않는다');
    });

    test('올리는 중: 기능 목록을 읽는 사이 취소하면 GR에 그대로, 단계로 끌려가지 않는다', () async {
      final repo = _HoldActionsRepo();
      final f = testFlow(guidance: repo);
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, twoScreenAction);
      await f.dispatch(ActionId.guideNext); // 2단계 카드
      await f.dispatch(ActionId.guideMismatch);
      await f.dispatch(ActionId.capturePick, SampleImage.chat.id);
      await f.dispatch(ActionId.captureConfirm);
      repo.holdNext();
      final run = f.dispatch(ActionId.analyzeRun);
      await repo.waiting;
      await f.dispatch(ActionId.analyzeCancel);
      repo.release();
      await run;
      expect(
        f.screen,
        ScreenId.gr,
        reason: '채팅 화면은 2단계와 맞지만, 취소했으니 단계로 가지 않는다',
      );
      expect(f.uploading, isTrue, reason: '다시 분석하면 그때 맞춘다');
      expect(f.locating, isFalse);
    });
  });

  // 4.2 6번 6-4c: 새 사진을 받으면 고른 기능은? — 기능을 유지하는 길은 "화면 올리기" 하나뿐 (시스템설계 3-6).
  group('새 사진과 고른 기능', () {
    // 왕복 기능(1 설정 → 2 채팅 → 3 설정, 3단계 대상은 화면에 없음)으로 3단계에서 E에 선다.
    // 단계 번호가 2라서 "단계 번호를 버린다"를 볼 수 있다 (1단계짜리 기능이면 원래 0이라 못 봄 — 6-4c 점검 S1).
    Future<void> toStep3Error(GuideFlow f) async {
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, roundTripAction);
      await f.dispatch(ActionId.guideNext); // 2단계 카드
      await f.dispatch(ActionId.guideNext); // 3단계 → NO_TARGET
      expect(f.screen, ScreenId.e);
      expect(f.error, ErrorCode.noTarget);
      expect(f.step, 2);
    }

    test('갤러리: 안내 중 오류(E) → 다른 이미지 선택 → 사용: 기능·단계 번호를 버린다', () async {
      final f = testFlow(guidance: const TwoScreenGuidance());
      await _pickSample(f, SampleImage.settings);
      await toStep3Error(f);
      await f.dispatch(ActionId.captureRetake); // E "다른 이미지 선택" → 목록
      await f.dispatch(ActionId.capturePick, SampleImage.chat.id);
      await f.dispatch(ActionId.captureConfirm);
      expect(f.screen, ScreenId.gr);
      expect(f.action, isNull, reason: '올리기가 아니니 앞 안내의 기능은 남기지 않는다');
      expect(f.step, 0, reason: '3단계(2)였던 번호도 버린다');
      expect(f.uploading, isFalse);
    });

    test('카메라: 안내 중 오류(E) → 다시 촬영: 기능·단계 번호를 버린다', () async {
      final camera = FakeCameraInput();
      final f = testFlow(camera: camera, guidance: const TwoScreenGuidance());
      await f.dispatch(ActionId.captureCamera); // CP
      await f.dispatch(ActionId.captureCamera); // CR (설정)
      await toStep3Error(f);
      await f.dispatch(ActionId.captureRetake); // 카메라 세션이라 바로 촬영
      expect(f.screen, ScreenId.cr);
      expect(f.action, isNull);
      expect(f.step, 0, reason: '3단계(2)였던 번호도 버린다');
    });

    test('올리는 중이면 새 사진을 받아도 기능·단계 번호는 그대로 (맞추기에 쓴다)', () async {
      final f = testFlow(guidance: const TwoScreenGuidance());
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, twoScreenAction);
      await f.dispatch(ActionId.guideNext);
      await f.dispatch(ActionId.guideMismatch);
      await f.dispatch(ActionId.capturePick, SampleImage.chat.id);
      await f.dispatch(ActionId.captureConfirm);
      expect(f.screen, ScreenId.gr);
      expect(f.action?.actionId, twoScreenAction.actionId);
      expect(f.step, 1);
    });

    test('카메라 세션에서 올리는 중이면 찍은 뒤에도 기능·단계 번호는 그대로', () async {
      final camera = FakeCameraInput();
      final f = testFlow(camera: camera, guidance: const TwoScreenGuidance());
      await f.dispatch(ActionId.captureCamera);
      await f.dispatch(ActionId.captureCamera);
      await f.dispatch(ActionId.analyzeRun);
      await f.dispatch(ActionId.guideStart, twoScreenAction);
      await f.dispatch(ActionId.guideNext);
      camera.sample = SampleImage.chat;
      await f.dispatch(ActionId.guideMismatch);
      expect(f.screen, ScreenId.cr);
      expect(f.action?.actionId, twoScreenAction.actionId);
      expect(f.step, 1);
    });
  });

  // 협업규격 3.4 호출 시점 "오류 뒤 떠남", 시스템설계 10-1 "복구 단계에서 다시 고르는 순간 지운다" (4.2 7번)
  group('오류 뒤 떠남: 복구 단계에서 다시 고르는 순간 앞 복사본을 지운다', () {
    /// 갤러리로 한 장 고르고 분석이 실패해 E에 선 흐름. 카메라는 [camera]를 쓴다.
    Future<GuideFlow> atError(
      _RecordingFiles files,
      FakeCameraInput camera, {
      GalleryInput? gallery,
    }) async {
      final f = testFlow(
        files: files,
        camera: camera,
        gallery: gallery,
        analyzer: FakeAnalyzer(
          delay: Duration.zero,
          failWith: ErrorCode.analysisFailed,
        ),
      );
      await _pickSample(f, SampleImage.settings);
      await f.dispatch(ActionId.analyzeRun);
      expect(f.screen, ScreenId.e);
      expect(f.picked, isNotNull, reason: 'E에 섰을 때는 아직 복사본이 있다');
      return f;
    }

    // "누르는 순간 지운다"(10-1)를 확인하려고, 입력 포트가 불리는 그때 지운 목록을 찍어 둔다.
    // 화면 알림(notifyListeners)은 dispatch가 다 끝난 뒤 한 번이라 순서를 볼 수 없다.

    test('E → 갤러리 → 목록(G): 권한 확인을 부르기 전에 지운다', () async {
      final files = _RecordingFiles();
      final seenAtAccess = <List<String>>[];
      final gallery = _WatchGallery(
        files,
        onAccess: () => seenAtAccess.add([...files.released]),
      );
      final f = await atError(
        files,
        FakeCameraInput(files: files),
        gallery: gallery,
      );
      final first = f.picked!.path;

      await f.dispatch(ActionId.captureGallery);
      expect(f.screen, ScreenId.g);
      expect(seenAtAccess.last, [first], reason: '갤러리를 여는 순간 이미 지워져 있다');
      expect(files.released, [first]);
      expect(f.picked, isNull);
    });

    test('E → 카메라 → 권한 거부(DENY) → 갤러리: 카메라를 부르기 전에 지우고, 두 번 지우지 않는다', () async {
      final files = _RecordingFiles();
      final seenAtTake = <List<String>>[];
      final f = await atError(
        files,
        _WatchCamera(
          files,
          status: PickStatus.permissionDenied,
          onTake: () => seenAtTake.add([...files.released]),
        ),
      );
      final first = f.picked!.path;

      await f.dispatch(ActionId.captureCamera);
      expect(f.screen, ScreenId.deny);
      expect(seenAtTake.single, [first], reason: '카메라를 여는 순간 이미 지워져 있다');
      expect(files.released, [first]);

      await f.dispatch(ActionId.captureGallery); // DENY의 "갤러리에서 선택"
      expect(f.screen, ScreenId.g);
      expect(files.released, [first], reason: '이미 지운 것을 또 지우지 않는다');
    });

    test('E → 카메라 → 취소: E에 그대로, 복사본은 지운다 (E는 사진을 그리지 않는다)', () async {
      final files = _RecordingFiles();
      final f = await atError(
        files,
        FakeCameraInput(files: files, status: PickStatus.cancelled),
      );
      final first = f.picked!.path;

      await f.dispatch(ActionId.captureCamera);
      expect(f.screen, ScreenId.e);
      expect(files.released, [first]);
      expect(f.picked, isNull);
    });

    test('복구가 아닌 곳은 그대로: CR에서 다시 찍기 → 취소하면 앞 사진이 남는다', () async {
      final files = _RecordingFiles();
      final camera = FakeCameraInput(files: files);
      final f = testFlow(files: files, camera: camera);
      await f.dispatch(ActionId.captureCamera); // → CP
      await f.dispatch(ActionId.captureCamera); // → CR
      final first = f.picked!.path;

      camera.status = PickStatus.cancelled;
      await f.dispatch(ActionId.captureRetake);
      expect(f.screen, ScreenId.cr);
      expect(f.picked!.path, first, reason: 'CR은 앞 사진을 계속 그린다');
      expect(files.released, isEmpty);
    });
  });
}

class _RecordingCleanup implements InputCleanup {
  var cleared = 0;
  var settingsOpened = 0;
  @override
  Future<void> clearLeftovers() async => cleared++;
  @override
  Future<void> openAppSettings() async => settingsOpened++;
  @override
  Future<void> release(PickedImage image) async {}
}

/// 분석 요청 수를 세는 가짜 분석기 (다른 화면의 단계에서 분석하지 않는지 보려고)
/// [unknownNext]를 켜면 다음 한 번은 "화면을 모름"(성공인데 화면 ID 없음)으로 답하는 분석기 (UNKNOWN_SCREEN 시험용)
class _UnknownOnceAnalyzer implements ScreenAnalyzer {
  final _inner = FakeAnalyzer(delay: Duration.zero);
  var unknownNext = false;
  @override
  Future<AnalysisResult> analyze(AnalyzeRequest request) async {
    if (unknownNext && request.target == null) {
      unknownNext = false;
      return AnalysisResult(requestId: request.requestId, ok: true);
    }
    return _inner.analyze(request);
  }
}

/// [holdNext]를 부르면 다음 한 번의 기능 목록(actionsFor)을 [release]까지 붙잡는 맵 (E-5 취소 시험용).
/// 붙잡기 시작하면 [waiting]이 끝난다. 맵 내용은 두 화면 맵 그대로.
class _HoldActionsRepo implements GuidanceRepository {
  final _inner = const TwoScreenGuidance();
  Completer<void>? _gate; // 다음 호출이 붙잡을 문
  Completer<void>? _held; // 지금 붙잡고 있는 문 ([release]가 연다)
  final _started = Completer<void>();

  void holdNext() => _gate = Completer<void>();
  Future<void> get waiting => _started.future;
  void release() => _held?.complete();

  @override
  Future<GuidanceFragment> fragment() => _inner.fragment();
  @override
  Future<List<GuideAction>> actionsFor(String screenId) async {
    final gate = _gate;
    if (gate != null) {
      _gate = null;
      _held = gate;
      _started.complete();
      await gate.future;
    }
    return _inner.actionsFor(screenId);
  }

  @override
  Future<String> activeRevision() => _inner.activeRevision();
}

class _CountingAnalyzer implements ScreenAnalyzer {
  final _inner = FakeAnalyzer(delay: Duration.zero);
  var calls = 0;
  @override
  Future<AnalysisResult> analyze(AnalyzeRequest request) {
    calls++;
    return _inner.analyze(request);
  }
}

/// 설정 화면에 있지 않은 글자를 선택자로 쓰는 한 단계 기능 (NO_TARGET 시험용)
class _MissingTargetRepo implements GuidanceRepository {
  const _MissingTargetRepo();
  @override
  Future<GuidanceFragment> fragment() async => DemoGuidance.fragment;
  @override
  Future<List<GuideAction>> actionsFor(String screenId) async => const [
    GuideAction(
      actionId: 'settings.missing',
      screenId: 'demo.settings',
      title: '없는 메뉴',
      description: '화면에 없는 글자',
      steps: [
        GuideStep(
          screenId: 'demo.settings',
          selector: '화면에없는글자',
          instruction: '없는 메뉴를 눌러주세요',
          result: '',
        ),
      ],
    ),
  ];
  @override
  Future<String> activeRevision() async => 't';
}

/// revision을 늦게 돌려주는 기능 맵 (연타 시험용)
class _SlowRevision extends DemoGuidanceRepository {
  @override
  Future<String> activeRevision() =>
      Future.delayed(const Duration(milliseconds: 50), () => 'slow');
}

/// 목록을 늦게 돌려주는 기록 저장소 (연타 시험용)
class _SlowHistory extends InMemoryHistoryRepository {
  @override
  Future<List<HistoryEntry>> list() =>
      Future.delayed(const Duration(milliseconds: 50), super.list);
}

/// 결과를 손으로 돌려주는 공유 (잠금 시험용)
class _HoldSharer implements Sharer {
  var calls = 0;
  final _pending = <Completer<ShareOutcome>>[];

  @override
  Future<ShareOutcome> shareText(String text) {
    calls++;
    final c = Completer<ShareOutcome>();
    _pending.add(c);
    return c.future;
  }

  void finish(ShareOutcome o) => _pending.removeAt(0).complete(o);
}
