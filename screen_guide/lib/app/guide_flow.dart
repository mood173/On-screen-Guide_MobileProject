// 생성자 인자 이름은 공개(analyzer, guidance …), 필드는 비공개로 두려고 initializing formal을 쓰지 않는다.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:screen_guide/app/stage.dart';
import 'package:screen_guide/app/stage_table.dart';
import 'package:screen_guide/features/analyze/domain/scan_service.dart';
import 'package:screen_guide/features/analyze/domain/screen_analyzer.dart';
import 'package:screen_guide/features/capture/domain/image_input.dart';
import 'package:screen_guide/features/guidance_map/domain/guidance.dart';
import 'package:screen_guide/features/guidance_map/domain/map_updater.dart';
import 'package:screen_guide/features/history/domain/history.dart';
import 'package:screen_guide/features/share/domain/share_draft.dart';
import 'package:screen_guide/features/share/domain/sharer.dart';
import 'package:screen_guide/shared/contracts/action_id.dart';
import 'package:screen_guide/shared/contracts/analysis.dart';
import 'package:screen_guide/shared/contracts/error_code.dart';
import 'package:screen_guide/shared/contracts/flow_state.dart';
import 'package:screen_guide/shared/contracts/screen_id.dart';
import 'package:screen_guide/shared/share_text.dart';
import 'package:screen_guide/shared/step_match.dart';

/// 흐름 입구 (시스템설계_최종 6-2).
///
/// 화면(셀)은 [dispatch]로 [ActionId]만 올린다. 여기서 관문([allowed])을 통과한 행동만 처리하고,
/// 결과를 상태로 바꿔 [notifyListeners]로 알린다. 화면은 상태를 보고 다시 그리기만 한다.
///
/// 흐름은 포트(인터페이스)만 안다. 구현은 app/bootstrap.dart와 시험 코드가 생성자로 넘긴다 (협업규격_최종 2장).
class GuideFlow extends ChangeNotifier {
  GuideFlow({
    required ScreenAnalyzer analyzer,
    required GuidanceRepository guidance,
    required HistoryRepository history,
    required GalleryInput galleryInput,
    required CameraInput cameraInput,
    required InputCleanup inputCleanup,
    required Sharer sharer,
    required MapUpdater mapUpdater,
    required ScanService scanService,
    this.slowAfter = const Duration(seconds: 3),
    DateTime Function() now = DateTime.now,
  }) : _analyzer = analyzer,
       _guidance = guidance,
       _history = history,
       _gallery = galleryInput,
       _camera = cameraInput,
       _cleanup = inputCleanup,
       _sharer = sharer,
       _mapUpdater = mapUpdater,
       _scan = scanService,
       _now = now;

  // ── 연결 지점 (포트) ──
  final ScreenAnalyzer _analyzer; // 강민준 (Kotlin 채널)
  final GuidanceRepository _guidance; // 최정혁 (기능 맵)
  final HistoryRepository _history; // 최정혁 (기록)
  final GalleryInput _gallery; // 최정혁 (사진 가져오기)
  final CameraInput _camera; // 최정혁 (기기 기본 카메라)
  final InputCleanup _cleanup; // 최정혁
  final Sharer _sharer; // 최정혁 — SHARE의 "보내기"(shareSend)에서만 부른다
  final MapUpdater _mapUpdater; // 최정혁
  final ScanService _scan; // 강민준 (접근성 ■ 수집 준비)

  /// 기록 시각 (시험에서 고정할 수 있게 주입)
  final DateTime Function() _now;

  /// 이 시간이 지나도 분석이 끝나지 않으면 [slow]를 켠다 (계약 v1 결정 3: 오류로 끊지 않음).
  final Duration slowAfter;

  // ───────────── 상태 (화면이 읽는 값) ─────────────
  ScreenId screen = ScreenId.h;
  FlowState state = FlowState.idle;

  /// 이번 세션의 입력 방식 (갤러리·카메라). 복구 화면의 버튼과 기록에 쓴다.
  InputKind? input;

  /// G: 최근 사진 목록
  List<GalleryItem> galleryItems = const [];

  /// GS: 목록에서 고른 칸
  String? selectedId;

  /// 가져온 사진 (앱 복사본). 세션이 끝날 때 [InputCleanup.release]로 지운다.
  PickedImage? picked;

  /// 지금 사진의 분석 결과 (RG). 사진을 놓거나 새로 받으면 같이 비운다 — 결과는 그 사진의 것.
  /// 화면 올리기로 사진을 바꾸면 올린 사진의 결과가 된다 (한 번에 한 장, C01).
  AnalysisResult? result;

  /// 고른 기능과 현재 단계
  GuideAction? action;
  int step = 0;

  /// 현재 단계에서 찾은 목표 UI. 단계 화면에서 다시 찾는 중이면 null.
  TargetMatch? target;

  /// 숨은 구역 안내 (강민준 12/02). 대상이 사진엔 안 보이지만 트리로 위치를 알 때 분석기가 준 한 문장.
  /// 있으면 [currentStep]의 보조 문구 앞에 붙여 기존 안내 카드에 그대로 보인다 (화면 코드는 바뀌지 않음).
  String? stepHint;

  /// 단계 화면 안에서 대상을 다시 찾는 중
  bool locating = false;

  ErrorCode? error;

  /// 분석이 [slowAfter]를 넘김 → "조금 더 걸리고 있어요"
  bool slow = false;

  /// 공유 전 확인(P)에서 "확인했어요"를 눌렀는가. 꺼져 있으면 `shareSend`를 잠근다.
  /// 화면이 바꿀 수 없게 비공개로 두고 읽기만 열어 둔다 (협업규격 3.6: 세션 값은 흐름이 가진다).
  /// 끄는 곳: 공유 단계에 들어올 때 [_onEnter]. 켜는 곳: P의 "확인했어요" [_shareConfirm] 한 곳뿐.
  bool get shareConfirmed => _shareConfirmed;
  bool _shareConfirmed = false;

  /// 공유할 내용 (P·SHARE가 읽는다). `sharePrepare`를 누를 때 만들고, 공유 단계를 떠날 때 _onExit(share)가 지운다.
  /// P는 이 안의 [ShareDraft.candidates]만 읽는다 (검토 결론 5장: 확인 화면이 받는 값은 유형과 가린 값의 목록만).
  ShareDraft? shareDraft;

  /// SHARE 화면 미리보기 = 실제로 보낼 글. 보내기(_shareSend)와 같은 함수로 만든다 → 보이는 것과 보내는 것이 같다.
  String? get shareText {
    final d = shareDraft;
    return d == null ? null : buildShareText(title: d.title, steps: d.steps);
  }

  /// 사진을 가져오는 중 (갤러리 권한·목록·사용, 카메라 촬영). 켜져 있으면 [allowed]가 모든 버튼을 잠근다.
  /// 켜고 끄는 곳: `_openGallery`·`_confirm`·`_takePhoto`의 try/finally (어느 길로 끝나도 꺼진다).
  bool get capturing => _capturing;
  bool _capturing = false;

  /// 기록·설정 값을 읽는 중 (목록·한 건·지우기·revision). 켜져 있으면 [allowed]가 모든 버튼을 잠근다.
  /// 읽는 사이 다른 탭을 누르면, 늦게 끝난 읽기가 마지막에 누른 화면을 덮어쓰기 때문 (5-3a 점검에서 발견).
  /// 켜고 끄는 곳: `_openHistory`·`_openEntry`·`_deleteEntry`·`_openSettings`의 try/finally.
  bool get loadingRecords => _loadingRecords;
  bool _loadingRecords = false;

  /// 이번 안내를 이미 기록에 저장했는가 (E-6). 저장한 뒤에는 같은 안내를 다시 저장하지 않는다.
  bool _historySaved = false;

  /// 공유 시트가 떠 있는 중. 켜져 있으면 [allowed]가 모든 버튼을 잠근다 ("보내기" 두 번 → 시트 두 번 방지).
  /// 켜고 끄는 곳: `_shareSend`의 try/finally.
  bool get sharing => _sharing;
  bool _sharing = false;

  /// 안내 중 "화면 올리기"로 새 사진을 받는 중 (6-4, 검토 결론 4-2 3번, 시스템설계 3-6 "기능을 유지한 채 입력만 다시").
  /// 고른 기능·단계 번호는 그대로 둔다.
  /// 켜는 곳: `guideMismatch`([_startUpload]) 한 곳.
  /// 끄는 곳(모두 [_endUpload]): 올리기를 취소하거나 입력 쪽 예외로 단계 화면에 그대로일 때, 받기 전 목록에서 뒤로,
  /// 다른 기능을 고를 때([_startGuide]), 홈([_reset]), 올린 사진을 단계에 맞췄을 때([_matchUploaded]).
  bool get uploading => _uploading;
  bool _uploading = false;

  /// 올리기를 시작할 때 보던 사진. 목록(G)에서 뒤로 갈 때 "아직 새 사진을 받기 전인가"를 이 사진과 **같은 것인지**로 본다.
  /// 분석 결과(`result`)로 보면 안 된다: 새 사진을 분석하면 결과가 다시 생겨 "받기 전"으로 잘못 읽힌다
  /// (6-4a 재점검: 새 사진 분석 → RG → 뒤로 ×3 → G → 뒤로가 맞추기 없이 단계로 갔음).
  PickedImage? _uploadFrom;

  /// 권한이 거부된 입력 방식 (협업규격 3.4 "거부된 입력 방식을 세션에 기록", 3.6 세션 값).
  /// 권한 안내 화면(DENY)이 이 값을 보고 "설정 열기"와 "다른 방법으로 대신하기"를 고른다.
  InputKind? get deniedInput => _deniedInput;
  InputKind? _deniedInput;

  /// 아직 없는 기능을 눌렀을 때 한 번 보여 줄 문구. 화면이 보여 준 뒤 [clearNotice]를 부른다.
  String? notice;

  String? _pendingId;
  int _seq = 0;
  Timer? _slowTimer;

  /// 식별된 화면에서 고를 수 있는 기능 (GuidanceRepository.actionsFor 결과)
  List<GuideAction> availableActions = const [];

  // ── 기록 화면(HISTORY)이 읽는 값. 안내 세션 값이 아니다 (시스템설계 9장 "세션 변화 —") ──
  // 기록 단계를 떠날 때 _onExit(records)가 비운다.

  /// 기록 목록 (최근 것부터). 탭으로 들어올 때와 지운 뒤에 다시 읽는다.
  List<HistoryEntry> historyItems = const [];

  /// 펼쳐 본 기록 한 건 (다시 보기). null이면 목록만 보인다.
  HistoryEntry? openedEntry;

  /// 설정 화면(SETTINGS)에 보이는 기능 맵 revision (역할설계 D7). 설정 탭으로 들어올 때 읽는다.
  /// 기록 ↔ 설정은 같은 기록 단계라 서로 오가도 _onExit(records)가 돌지 않는다 → 위 기록 값이 남지만,
  /// 기록 탭으로 돌아오면 _openHistory가 새로 읽으니 화면에 낡은 값이 보이지 않는다.
  String? mapRevision;

  int get totalSteps => action?.steps.length ?? 0;
  GuideStep? get currentStep {
    final s = action?.steps[step];
    final h = stepHint;
    if (s == null || h == null) return s;
    return GuideStep(
      screenId: s.screenId,
      selector: s.selector,
      instruction: s.instruction,
      result: '$h\n${s.result}',
      viewId: s.viewId,
      desc: s.desc,
    );
  }

  /// 지금 단계가 **지금 사진과 다른 화면**의 단계인가 (검토 결론 4-2·4-3 "화면 필요", 협업규격 3.4).
  /// 그렇다면 사진에서 찾지 않고 글 안내 카드로 보여 준다 — 오류가 아니다.
  /// 따로 저장하지 않고 단계의 화면 ID와 사진의 분석 결과 화면 ID로 그때그때 계산한다 (지울 값이 없다).
  bool get stepOnOtherScreen {
    final s = currentStep;
    final shown = result?.screenId;
    return s != null && shown != null && s.screenId != shown;
  }

  // ───────────── 준비 단계 (앱 시작) ─────────────

  /// 앱 시작 때 한 번. 남은 복사본 청소와 맵 갱신 확인을 시작하고 결과를 기다리지 않는다 (협업규격_최종 3.4).
  void start() {
    unawaited(_cleanup.clearLeftovers());
    unawaited(_mapUpdater.checkForUpdate());
  }

  // ───────────── 관문: 단계 설정표를 본다 (시스템설계_최종 3-1, 6-2 ①) ─────────────

  /// 표(고정)가 정한 버튼에서, 흐름의 상태에 따라 더 잠근다.
  /// 표 = "이 장면에서 원래 누를 수 있는 것", 여기 = "지금 이 순간 막아야 하는 것".
  Set<ActionId> get allowed {
    // 사진을 가져오는 중에는 모든 버튼 잠금 (연타 차단, 11/14 점검에서 발견).
    // 카메라가 두 번 열리거나, 가져오는 사이 뒤로 가서 늦게 온 사진이 엉뚱한 화면을 띄우는 일을 막는다.
    if (_capturing) return {};
    // 기록·설정 값을 읽는 중에도 같은 이유로 모두 잠금 (늦게 끝난 읽기가 화면을 덮어쓰지 않게)
    if (_loadingRecords) return {};
    // 공유 시트가 떠 있는 동안에도 같은 이유로 모두 잠금
    if (_sharing) return {};
    final s = {...StageTable.always, ...StageTable.allowedOn(screen)};
    // 대상을 찾는 중에는 단계 버튼 잠금 (3-6, 중복 실행 차단)
    if (locating) s.removeAll(_stepActions);
    // P에서 확인하기 전에는 보낼 수 없다 (기능별_검토_결론 5장 관문, 필수)
    if (!_shareConfirmed) s.remove(ActionId.shareSend);
    // 같은 안내를 두 번 저장하지 않는다 (E-6)
    if (_historySaved) s.remove(ActionId.historySave);
    return s;
  }

  static const _stepActions = {
    ActionId.guideNext,
    ActionId.guidePrev,
    ActionId.guideMismatch,
  };

  bool allows(ActionId id) => allowed.contains(id);

  // ───────────── 화면 틀: 진행 표시 (시스템설계_최종 4-1) ─────────────

  /// 진행 표시 5칸 중 지금 칸 (1 입력 ~ 5 완료). 진행 표시가 없는 화면이면 null.
  /// 복구 화면은 실패한 단계의 칸에 멈춘다 (3-9).
  int? get progress {
    final stage = screen.stage == Stage.recover ? _failedStage : screen.stage;
    if (stage == null) return null;
    return StageTable.ruleFor(stage).progress;
  }

  /// 마지막으로 실패한 단계. 복구 단계에 들어올 때(_onEnter) 정하고 [_reset]이 지운다.
  /// 오류 화면끼리(E ↔ DENY)는 같은 복구 단계라 _onEnter가 돌지 않으므로 처음 실패한 단계가 남는다.
  Stage? _failedStage;

  // ───────────── dispatch = 버튼 등록부 (협업규격 4.2 5번, 역할설계 U4 "switch 문") ─────────────
  //
  // 관문([allows])이 "지금 눌러도 되나"를 정하고, 이 switch가 "누르면 무엇을 하나"를 정한다.
  // default를 두지 않는다: ActionId가 새로 생기고 갈래를 안 쓰면 컴파일 오류가 난다
  // (일정_현실검토 3-2 — "모든 ID에 핸들러" 시험이 하던 일을 컴파일러가 한다).
  // 아직 없는 기능도 숨기지 않고 하나씩 적어서 [_notReady]로 보낸다 (시스템설계 6-2 ActionRegistry 줄: "핸들러가 있거나 '준비 중'으로 명시").

  /// 누르면 "준비 중" 문구만 나오는 버튼. 기능을 만들면 여기서 빼고 [handle]의 switch에 진짜 갈래를 쓴다.
  /// 시험(guide_flow_test "버튼 등록부")이 28개 모두를 [handle]로 눌러 이 목록과 실제 동작이 같은지 본다.
  static const notReady = {
    // 이번 제출에서 만들지 않는 것
    ActionId.syncToggle, // 동기화 동의 (일정_현실검토 3-2 [제안]: 설정 화면에서 뺌)
    ActionId.mapCheck, // Firebase 맵 갱신 (일정_현실검토 3-2: 지금 뺌)
    ActionId.overlayStart, // N01 앱 위 오버레이 안내 (일정 제외 — 안내는 기존 사진/글 카드로)
    ActionId.overlayStop,
    ActionId.overlayRescan,
  };

  /// 아직 없는 기능을 눌렀을 때의 문구 (화면·시험이 같은 값을 쓰게 한 곳에 둔다).
  static const notReadyNotice = '이 기능은 아직 준비 중이에요';

  /// 화면이 부르는 입구: 관문 → 처리 → 알림.
  ///
  /// 포트 구현이 계약을 어기고 예외를 던져도 화면이 멈추지 않게 여기서 한 번 받는다 (E-4).
  /// 알림은 finally에서 부른다 — 예외로 끝나도 화면이 바뀐 상태를 그려야 하기 때문.
  Future<void> dispatch(ActionId id, [Object? arg]) async {
    if (!allows(id)) return;
    try {
      await handle(id, arg);
    } catch (e, st) {
      debugPrint('[flow] $id 실패: $e\n$st');
      _pendingId = null;
      _slowTimer?.cancel();
      slow = false;
      locating = false;
      _capturing = false;
      _loadingRecords = false;
      _sharing = false;
      notice = '문제가 생겼어요. 다시 시도해 주세요';
      // 분석 중에 터졌으면 스피너에 갇히지 않게 오류 화면으로 보낸다.
      if (screen.stage == Stage.analyze) _fail(ErrorCode.analysisFailed);
    } finally {
      notifyListeners();
    }
  }

  /// 버튼 등록부: "누르면 무엇을 하나"만. 관문을 거치지 않으므로 화면은 반드시 [dispatch]를 부른다.
  /// 시험만 직접 부른다 — 관문이 막는 버튼(홈에서 못 누르는 공유·기록 등)도 등록부를 확인하려고 (5-1 점검에서 발견).
  @visibleForTesting
  Future<void> handle(ActionId id, [Object? arg]) async {
    switch (id) {
      case ActionId.captureGallery:
        await _openGallery();
      case ActionId.captureCamera:
        await _openCamera();
      case ActionId.settingsOpenPermission:
        // 기기의 앱 권한 설정 화면을 연다 (협업규격 3.5). 화면은 그대로 — 돌아오면 DENY에서 다시 시도.
        await _cleanup.openAppSettings();
      case ActionId.capturePick:
        if (arg is String) _pick(arg);
      case ActionId.captureConfirm:
        await _confirm();
      case ActionId.captureRetake:
        await _retake();
      case ActionId.analyzeRun:
        await _analyzeFirst();
      case ActionId.analyzeCancel:
        _cancel();
      case ActionId.guideStart:
        if (arg is GuideAction) await _startGuide(arg);
      case ActionId.guideNext:
        await _next();
      case ActionId.guidePrev:
        if (step > 0) {
          step--;
          await _locate();
        }
      case ActionId.guideMismatch:
        await _startUpload(); // 같은 기능을 유지한 채 새 화면을 받는다 (6-4)
      case ActionId.navBack:
        await _back();
      case ActionId.navHome:
        await _reset();
      case ActionId.historySave:
        await _saveHistory();
      case ActionId.navHistory:
        await _openHistory();
      case ActionId.historyOpen:
        if (arg is String) await _openEntry(arg);
      case ActionId.historyDelete:
        if (arg is String) await _deleteEntry(arg);
      case ActionId.navSettings:
        await _openSettings();
      case ActionId.sharePrepare:
        _sharePrepare();
      case ActionId.shareConfirm:
        _shareConfirm();
      case ActionId.shareSend:
        await _shareSend();
      case ActionId.overlaySetup:
        await _scanSetup(); // 홈 "화면 실시간 스캔" (강민준)
      // ── 아직 없는 기능: 하나씩 적는다 (목록은 [notReady]와 같아야 한다) ──
      case ActionId.syncToggle:
      case ActionId.mapCheck:
      case ActionId.overlayStart:
      case ActionId.overlayStop:
      case ActionId.overlayRescan:
        _notReady();
    }
  }

  /// 아직 없는 기능: 화면은 그대로 두고 문구만 한 번 보여 준다.
  void _notReady() => notice = notReadyNotice;

  /// 홈 "화면 실시간 스캔": 접근성 ■ 버튼을 쓸 수 있게 한다 (강민준).
  /// 켜져 있으면 누르는 법만 알리고, 꺼져 있으면 설정을 연다 (켜는 것은 사용자). 화면은 그대로.
  /// 이후 ■ → 트리·스크린샷 저장 → 갤러리 화면은 Kotlin 서비스와 app/capture_link.dart가 잇는다.
  Future<void> _scanSetup() async {
    if (await _scan.isOn()) {
      notice = scanReadyNotice;
    } else {
      notice = scanOffNotice;
      await _scan.openSettings();
    }
  }

  static const scanReadyNotice = '안내받을 앱 화면에서 접근성 버튼을 누르세요';
  static const scanOffNotice = '접근성 설정에서 「화면길잡이 화면 읽기」를 켜 주세요';

  void clearNotice() => notice = null;

  // ───────────── 입력 (갤러리) ─────────────
  Future<void> _openGallery() async {
    input = InputKind.gallery;
    _capturing = true;
    try {
      await _releaseIfRecovering();
      final access = await _gallery.requestAccess();
      if (access != PickStatus.ok) {
        return _onPickFailed(access, InputKind.gallery);
      }
      final page = await _gallery.recent();
      // 목록을 읽지 못한 것과 "사진이 0장"은 다르다 (E-3).
      if (page.failed) return _fail(ErrorCode.imageReadFailed);
      galleryItems = page.items;
      selectedId = null;
      _go(ScreenId.g, FlowState.idle);
    } finally {
      _capturing = false; // 어느 길로 끝나도 잠금을 푼다
    }
  }

  void _pick(String id) {
    selectedId = id;
    _go(ScreenId.gs, FlowState.idle);
  }

  /// "선택한 이미지 사용": 고른 한 장을 앱 복사본으로 준비한다. 앞 이미지의 복사본은 지운다.
  Future<void> _confirm() async {
    final id = selectedId;
    if (id == null) return;
    _capturing = true;
    try {
      await _releasePicked();
      final img = await _gallery.use(id);
      if (!img.ok) return _onPickFailed(img.status, InputKind.gallery);
      _receive(img);
      _go(ScreenId.gr, FlowState.picked);
    } finally {
      _capturing = false;
    }
  }

  /// 입력 포트의 실패 결과 → 화면 (협업규격 3.4 표). 갤러리·카메라가 같이 쓴다.
  ///
  /// | 결과 | 화면 |
  /// |---|---|
  /// | cancelled | 그 자리 유지 |
  /// | permissionDenied | DENY (`PERMISSION_DENIED`), 거부된 입력 방식 기록 |
  /// | readFailed | E (`IMAGE_READ_FAILED`) |
  /// | ok인데 파일 경로 없음 | 읽기 실패로 본다 (쓸 수 있는 이미지가 없다) |
  void _onPickFailed(PickStatus status, InputKind kind) {
    switch (status) {
      case PickStatus.cancelled:
        return;
      case PickStatus.permissionDenied:
        _deniedInput = kind;
        error = ErrorCode.permissionDenied;
        _go(ScreenId.deny, FlowState.denied);
      case PickStatus.readFailed:
      case PickStatus.ok:
        _fail(ErrorCode.imageReadFailed);
    }
  }

  // ───────────── 입력 (카메라) ─────────────

  /// 카메라 버튼(`captureCamera`, 단계 설정표상 H·CP·E에서만 열림).
  /// 홈에서 처음 고르면 권한 설명(CP)부터 (시스템설계 3-3), CP·E에서는 바로 기기 카메라를 연다
  /// (11/14 결정: 설명은 한 번이면 충분). CR·RC의 "다시 찍기"는 `captureRetake` → [_retake]로 온다.
  Future<void> _openCamera() async {
    input = InputKind.camera;
    if (screen == ScreenId.h) {
      _go(ScreenId.cp, FlowState.idle);
      return;
    }
    await _takePhoto();
  }

  /// 기기 기본 카메라로 한 장 찍는다 (13장 X2: 앱 안 카메라 화면 없음).
  /// 앞 사진은 **새 사진을 받은 뒤에** 지운다. 취소하면 앞 사진이 그대로 남아 지금 화면(CR 등)을 계속 그릴 수 있다.
  /// 단, 복구 단계(E·DENY)에서는 누르는 순간 지운다 ([_releaseIfRecovering]). 잠금을 켠 **뒤에** 불러야
  /// 기다리는 사이 연타가 들어오지 않는다.
  Future<void> _takePhoto() async {
    _capturing = true;
    try {
      await _releaseIfRecovering();
      final img = await _camera.takePhoto();
      if (!img.ok) return _onPickFailed(img.status, InputKind.camera);
      await _releasePicked();
      _receive(img);
      _go(ScreenId.cr, FlowState.picked);
    } finally {
      _capturing = false;
    }
  }

  /// 새 사진을 받았다 (갤러리 "사용"·카메라 촬영 두 곳이 같이 쓴다). 앞 사진 복사본은 부르기 전에 지운다.
  /// - 앞 사진의 분석 결과·오류 값은 버린다: E에서 다시 받아도 옛 오류 값이 안내 단계까지 남지 않게 (6-5 전수 탐색에서 찾음)
  /// - 올리는 중이 아니면 고른 기능·단계 번호도 버린다: 기능을 유지하는 길은 "화면 올리기" 하나뿐이다
  ///   (시스템설계 3-6, 6-4c). 남겨 두면 지금은 덮여 보이지 않지만 "무엇을 남기나"가 흐려진다.
  void _receive(PickedImage img) {
    picked = img;
    result = null;
    error = null;
    if (!_uploading) {
      action = null;
      step = 0;
    }
  }

  /// 갤러리 세션이면 [gallery], 카메라 세션이면 [camera] 장면.
  /// 같은 장면을 입력 방식만 달리 부르는 곳(분석 중·결과·확인)에서 쓴다 (시스템설계 3-0).
  ScreenId _scene({required ScreenId gallery, required ScreenId camera}) =>
      input == InputKind.camera ? camera : gallery;

  /// 다시 고르기: 카메라 세션이면 바로 다시 찍고, 갤러리면 지금 이미지의 복사본을 지우고 목록으로.
  /// 카메라 세션의 복구 단계(E)에서는 [_takePhoto]가 잠금을 켠 뒤 먼저 지운다.
  Future<void> _retake() async {
    if (input == InputKind.camera) return _takePhoto();
    await _releasePicked();
    selectedId = null;
    result = null;
    error = null;
    if (galleryItems.isEmpty) {
      await _openGallery();
    } else {
      _go(ScreenId.g, FlowState.idle);
    }
  }

  /// 앞 사진 복사본을 지운다. 분석 결과·테두리는 **그 사진의 것**이라 같이 놓는다:
  /// 사진은 없는데 결과만 남으면 "앞 사진이 아직 있다"로 잘못 읽힌다
  /// (6-4a 점검: 올리다 "사용" 실패 → E → 갤러리 → 뒤로가 사진 없는 단계 화면으로 갔음).
  Future<void> _releasePicked() async {
    final p = picked;
    picked = null;
    result = null;
    target = null;
    stepHint = null;
    if (p != null) await _cleanup.release(p);
  }

  /// 오류 뒤 떠남: 복구 단계(E·DENY)에서 다시 고르는 **순간** 앞 복사본을 지운다
  /// (시스템설계 10-1 "복구 단계에서 다시 고르거나 홈으로 가는 순간 지운다", 협업규격 3.4).
  /// E·DENY는 사진을 그리지 않고 그 사진을 다시 쓰는 버튼도 없어서, 카메라를 취소해도 잃는 것이 없다.
  /// 복구가 아닌 곳(CR의 다시 찍기 등)은 그대로 — 취소하면 앞 사진을 계속 그려야 한다 ([_takePhoto]).
  Future<void> _releaseIfRecovering() async {
    if (screen.stage == Stage.recover) await _releasePicked();
  }

  // ───────────── 분석 ─────────────

  /// 분석 요청 한 번. 요청 번호를 **맨 먼저** 정해 두어서, 기능 맵을 읽는 중이든 분석 중이든
  /// 취소·새 요청이 생기면 그 뒤의 응답은 버린다 (계약 v1 결정 3: Flutter가 requestId를 버림).
  /// 버린 경우 null.
  Future<AnalysisResult?> _analyze({TargetRequest? target}) async {
    final id = 'r${++_seq}';
    _pendingId = id;
    slow = false;
    _slowTimer?.cancel();
    _slowTimer = Timer(slowAfter, () {
      if (_pendingId == id) {
        slow = true;
        notifyListeners();
      }
    });
    final req = AnalyzeRequest(
      requestId: id,
      imagePath: picked!.path!,
      guidance: await _guidance.fragment(),
      target: target,
    );
    if (_pendingId != id) return null; // 맵을 읽는 사이에 취소됨
    final r = await _analyzer.analyze(req);
    if (_pendingId != id) return null; // 분석 중에 취소됐거나 더 새 요청이 있음
    _slowTimer?.cancel();
    _pendingId = null;
    slow = false;
    return r;
  }

  Future<void> _analyzeFirst() async {
    if (picked?.ok != true) return;
    _go(_scene(gallery: ScreenId.ga, camera: ScreenId.ca), FlowState.analyzing);
    notifyListeners();
    final r = await _analyze();
    if (r == null) return;
    if (!r.ok) return _fail(r.errorCode ?? ErrorCode.analysisFailed);
    if (r.screenId == null) return _fail(ErrorCode.unknownScreen);
    result = r;
    availableActions = await _guidance.actionsFor(r.screenId!);
    // 기다리는 사이 사용자가 취소했으면 결과 화면으로 끌고 가지 않는다 (E-5).
    if (screen.stage != Stage.analyze) return;
    if (_uploading && await _matchUploaded(r.screenId!)) return;
    // 평소: 결과 화면. 올리는 중인데 맞는 단계가 없으면(③) 같은 결과 화면에
    // "이 기능의 화면이 아니에요" 칸과 [다시 올리기]가 붙는다 ([notThisFeature]).
    _go(
      _scene(gallery: ScreenId.rg, camera: ScreenId.rc),
      FlowState.identified,
    );
  }

  /// 올린 사진을 고른 기능의 단계에 맞춘다 (6-4b, 검토 결론 4-2 3번 ①②③, 시스템설계 3-6).
  /// 맞는 단계가 있으면(①②) 결과 화면을 건너뛰고 그 단계로 가서 테두리를 찾는다 → true.
  /// 없으면(③) false — 올리기는 켜진 채 결과 화면으로 간다.
  Future<bool> _matchUploaded(String screenId) async {
    final k = matchStep(
      [for (final s in action!.steps) s.screenId],
      current: step,
      screenId: screenId,
    );
    if (k == null) return false;
    _endUpload();
    step = k;
    await _locate();
    return true;
  }

  /// 결과 화면이 "이 기능의 화면이 아니에요"(검토 결론 4-2 ③)를 보일 때.
  /// 올리는 중에 결과 화면에 있는 길은 맞추기가 실패한 경우([_analyzeFirst]) 하나뿐이다
  /// — 맞으면 단계로 가고, 기능을 다시 고르면 올리기가 끝난다.
  bool get notThisFeature =>
      _uploading && (screen == ScreenId.rg || screen == ScreenId.rc);

  /// 분석 취소 → 확인 장면(GR / CR)으로. 요청 번호 버리기·타이머 정지는 _onExit(analyze)가 한다.
  void _cancel() {
    _go(_scene(gallery: ScreenId.gr, camera: ScreenId.cr), FlowState.picked);
  }

  // ───────────── 안내 ─────────────
  Future<void> _startGuide(GuideAction a) async {
    _endUpload(); // 다른 기능(또는 같은 기능)을 처음부터 — 올리기는 끝 ("기능 다시 고르기", 4-2 ③)
    action = a;
    step = 0;
    await _locate();
  }

  /// "이 화면 올려서 짚어 보기" · "화면이 달라요" (같은 길, 검토 결론 4-2 3번).
  /// 기능·단계는 그대로 두고 세션의 입력 방식으로 새 사진만 받는다 (시스템설계 3-6 "세션이 입력 방식을 기억한다"):
  /// 갤러리면 목록(G), 카메라면 권한 설명 없이 바로 촬영(11/14 결정 — 설명은 한 번이면 충분).
  /// 앞 사진 복사본은 지금처럼 새 사진을 받을 때 지운다(갤러리 "사용"·카메라 촬영 뒤).
  Future<void> _startUpload() async {
    _uploading = true;
    _uploadFrom = picked;
    try {
      if (input == InputKind.camera) {
        await _takePhoto();
      } else {
        await _openGallery();
      }
    } finally {
      // 카메라를 닫거나 권한 창을 취소해(또는 입력 쪽 예외로) 단계 화면에 그대로면 올리기도 끝 (켜진 채 남지 않게)
      if (screen.stage == Stage.guide) _endUpload();
    }
  }

  void _endUpload() {
    _uploading = false;
    // 정리용: 켤 때마다 새로 기억하므로 동작은 같지만, 지운 사진의 객체를 붙들고 있지 않게 (6-4a 재점검 B6)
    _uploadFrom = null;
  }

  /// 올리는 중이고 아직 새 사진을 받기 전인가: 지금 사진이 올리기를 시작할 때 그 사진 **그대로**.
  /// 사진은 늘 새 객체로 받으므로(갤러리 "사용"·카메라 촬영) 같은 객체인지([identical])로 본다.
  /// `picked != null`은 지킴 줄: 지금 길로는 기억한 사진이 빈 값일 수 없지만, 둘 다 빈 값이면
  /// identical(null, null)이 참이 되어 사진 없는 단계로 가므로 막아 둔다 (6-4a 재점검 B7).
  bool get _uploadNotReceived =>
      _uploading && picked != null && identical(picked, _uploadFrom);

  /// 시험만 읽는다: 전수 탐색이 "올리기를 시작한 사진 그대로인가"를 상태 열쇠에 넣는다 (6-4d).
  /// 사진 경로만으로는 같은 샘플을 다시 받은 경우(경로 같음, 객체 다름)를 가르지 못한다.
  @visibleForTesting
  bool get uploadNotReceived => _uploadNotReceived;

  /// 현재 단계의 selector로 대상을 찾는다. 찾으면 D(step) 화면, 못 찾으면 E(NO_TARGET).
  /// 못 찾았어도 분석기가 숨은 구역 안내([AnalysisResult.hint])를 주면 D(step)에 머물고 안내에 덧붙인다.
  /// 단계가 지금 사진과 다른 화면이면 찾지 않고 D(step)에서 글 안내 카드로 (6-2, 검토 결론 4-2 2번 표).
  Future<void> _locate() async {
    final s = currentStep;
    if (s == null) return;
    _go(_stepScreen(step), FlowState.guiding);
    if (stepOnOtherScreen) {
      // 찾는 중에 "뒤로"로 이 카드에 오면 앞 단계의 분석이 아직 기다리는 중이다.
      // 요청 번호를 버려야 늦게 온 응답이 카드를 덮지 않는다 (계약 v1 결정 3, _onExit(analyze)와 같은 방식).
      _pendingId = null;
      _slowTimer?.cancel();
      slow = false;
      target = null;
      stepHint = null;
      locating = false;
      return;
    }
    target = null;
    stepHint = null;
    locating = true;
    notifyListeners();
    final r = await _analyze(
      target: TargetRequest(
        actionId: action!.actionId,
        stepIndex: step,
        selector: s.selector,
        viewId: s.viewId,
        desc: s.desc,
      ),
    );
    // 버려진 요청(null)이면 아무것도 건드리지 않는다: 그 사이 새 요청이 찾는 중일 수 있다.
    // 요청을 버린 곳(뒤로·카드·홈·예외 처리)이 찾는 중 표시를 스스로 끈다.
    if (r == null) return;
    locating = false;
    if (!r.ok) return _fail(r.errorCode ?? ErrorCode.analysisFailed);
    if (r.target == null) {
      if (r.hint == null) return _fail(ErrorCode.noTarget);
      // 사진에는 안 보이지만 트리로 어디 있는지 안다 → 오류 대신 안내 카드에 한 줄 덧붙인다
      stepHint = r.hint;
      return;
    }
    target = r.target;
  }

  Future<void> _next() async {
    if (step + 1 < totalSteps) {
      step++;
      await _locate();
    } else {
      _go(ScreenId.done, FlowState.done);
    }
  }

  // ───────────── 마무리 ─────────────

  /// 안내 기록 저장. 이미지·화면에서 읽은 글자·후보 값은 넣지 않는다.
  Future<void> _saveHistory() async {
    final a = action;
    if (a == null) {
      notice = '기능을 골라 안내를 받은 뒤 저장할 수 있어요';
      return;
    }
    final at = _now();
    await _history.save(
      HistoryEntry(
        id: 'h${at.microsecondsSinceEpoch}',
        actionId: a.actionId,
        actionTitle: a.title,
        stepInstructions: [for (final s in a.steps) s.instruction],
        input: picked?.input ?? input ?? InputKind.gallery,
        createdAt: at,
        // 지금 사진의 후보 유형 이름만 (화면을 올렸으면 올린 사진 것, 공유 준비와 같다)
        piiTypes: [
          for (final p in result?.pii ?? const <PiiCandidate>[]) p.type,
        ],
      ),
    );
    _historySaved = true;
    notice = '안내 기록에 저장했어요';
  }

  // ───────────── 공유 (시스템설계 3-8, 검토 결론 5장) ─────────────

  /// "공유하기" → P. 들어오는 곳은 마무리(DONE)와 기록(HISTORY) 두 곳 (3-8).
  /// 공유 단계로 넘어가면 기록 값이 비워지므로(_onExit(records)) **화면을 바꾸기 전에** 묶음을 먼저 만든다.
  void _sharePrepare() {
    final ShareDraft? d;
    switch (screen) {
      case ScreenId.done:
        // 마무리: 이번 세션의 기능과 **지금 사진**의 후보 (유형 + 가린 값).
        // 화면을 올렸으면 올린 사진의 후보다 — 앞 사진은 지웠고(C01), 공유하는 것은 글뿐이라
        // 확인 화면은 "이 화면에는 후보 N건" 알리는 화면이다 (검토 결론 5장, 6-4c 문서 점검)
        final a = action;
        d = a == null
            ? null
            : ShareDraft(
                title: a.title,
                steps: [for (final s in a.steps) s.instruction],
                candidates: [
                  for (final p in result?.pii ?? const <PiiCandidate>[])
                    ShareCandidate(type: p.type, masked: p.masked),
                ],
                from: ScreenId.done,
              );
      case ScreenId.history:
        // 기록: 펼쳐 둔 기록. 가린 값은 저장하지 않으므로 유형 이름만 (검토 결론 5장, 필수)
        final e = openedEntry;
        d = e == null
            ? null
            : ShareDraft(
                title: e.actionTitle,
                steps: e.stepInstructions,
                candidates: [
                  for (final t in e.piiTypes) ShareCandidate(type: t),
                ],
                from: ScreenId.history,
                historyId: e.id,
              );
      default:
        d = null; // 단계 설정표상 다른 화면에서는 열리지 않는다
    }
    if (d == null) return; // 공유할 내용이 없다 (기록을 펼치지 않음 등)
    shareDraft = d;
    _go(ScreenId.p, state); // 공유 단계에 들어갈 때 _onEnter(share)가 "확인함"을 지운다
  }

  /// P의 "확인했어요" → SHARE. 여기서만 "확인함"을 켠다 → shareSend가 열린다 (관문, 검토 결론 5장 필수).
  void _shareConfirm() {
    if (shareDraft == null) {
      // 버튼만 열려 있고 눌러도 아무 일이 없는 상태를 만들지 않는다 (E-9).
      notice = '공유할 내용이 없어요';
      return;
    }
    _shareConfirmed = true;
    _go(ScreenId.share, state);
  }

  /// SHARE의 "보내기". 관문이 "확인함"이 켜져 있을 때만 이 버튼을 연다 (P를 거친 뒤에만, 검토 결론 5장 필수).
  /// 보내는 것은 기능 제목 + 단계 문구로 만든 글뿐 (5-5a buildShareText).
  /// 결과 (3-8): 보냄·닫음 → 들어온 곳 / 실패 → 안내 문구 후 들어온 곳.
  Future<void> _shareSend() async {
    final text = shareText;
    // 관문이 막지만 한 번 더 확인 (보내는 곳은 여기 하나)
    if (text == null || !_shareConfirmed) return;
    _sharing = true;
    try {
      final outcome = await _sharer.shareText(text);
      switch (outcome) {
        case ShareOutcome.sent:
          notice = '공유했어요';
        case ShareOutcome.dismissed:
          break; // 사용자가 닫음: 문구 없이 돌아간다
        case ShareOutcome.unknown:
          // 플랫폼이 결과를 알려주지 않았다. 성공으로 단정하지 않고 사실만 알린다 (E-7, 11/23 결정).
          notice = '공유 시트를 열었어요';
        case ShareOutcome.failed:
          notice = '공유하지 못했어요. 다시 시도해 주세요';
      }
      await _leaveShare();
    } catch (e) {
      // 공유 시트·구현이 던져도 SHARE 화면에 갇히지 않게 한다 (E-2).
      debugPrint('[share] 실패: $e');
      notice = '공유하지 못했어요. 다시 시도해 주세요';
      await _leaveShare();
    } finally {
      _sharing = false; // 어느 길로 끝나도 잠금을 푼다
    }
  }

  /// 공유를 떠나 들어온 곳으로 (3-8 "뒤로 = 들어온 단계").
  /// 기록에서 왔으면 기록을 다시 읽고 그 기록을 펼친 채로 돌려놓는다 (떠날 때 기록 값이 비워졌으므로).
  Future<void> _leaveShare() async {
    final d = shareDraft;
    if (d == null || d.from == ScreenId.done) {
      _go(ScreenId.done, FlowState.done);
      return;
    }
    await _openHistory();
    final id = d.historyId;
    if (id != null) await _openEntry(id);
  }

  // ───────────── 설정 (시스템설계 3-9, 일정_현실검토 3-2 [제안] "권한 상태와 맵 revision 두 줄") ─────────────

  /// 하단 탭 "설정" → SETTINGS. 맵 revision을 읽어 둔다.
  /// 권한 상태는 읽지 않는다: 묻지 않고 상태만 읽는 포트가 없다 (requestAccess는 허용 창을 띄운다).
  /// 대신 화면이 "권한 관리" 줄로 기기 설정을 연다(settingsOpenPermission, 이미 있음). 11/22 결정 ㉮
  Future<void> _openSettings() async {
    _loadingRecords = true;
    try {
      mapRevision = await _guidance.activeRevision();
      _go(ScreenId.settings, FlowState.idle);
    } finally {
      _loadingRecords = false;
    }
  }

  // ───────────── 기록 (시스템설계 3-9, 9장) ─────────────

  /// 하단 탭 "기록" → HISTORY. 목록을 읽어 두고 화면은 [historyItems]만 그린다 (협업규격 3.6).
  Future<void> _openHistory() async {
    _loadingRecords = true;
    try {
      historyItems = await _history.list();
      openedEntry = null;
      _go(ScreenId.history, FlowState.idle);
    } finally {
      _loadingRecords = false;
    }
  }

  /// 다시 보기: 한 건을 읽어 펼친다 (9장: `HistoryRepository.get` → 단계 문구 목록).
  /// 그 사이 지워져 없으면 펼치지 않고 목록을 새로 읽는다.
  Future<void> _openEntry(String id) async {
    _loadingRecords = true;
    try {
      final e = await _history.get(id);
      if (e == null) {
        openedEntry = null; // 없는 기록이 펼쳐진 채 남지 않게 (E-8)
        historyItems = await _history.list();
        return;
      }
      openedEntry = e;
    } finally {
      _loadingRecords = false;
    }
  }

  /// 지우기. "정말 지울까요?" 확인은 화면이 먼저 받는다 (3-9 규칙, 확인창은 화면 전용 상태 — 4-2 규칙 3).
  /// 펼쳐 둔 기록을 지웠으면 펼침도 닫는다 (없는 기록이 화면에 남지 않게).
  Future<void> _deleteEntry(String id) async {
    _loadingRecords = true;
    try {
      await _history.delete(id);
      if (openedEntry?.id == id) openedEntry = null;
      historyItems = await _history.list();
    } finally {
      _loadingRecords = false;
    }
  }

  // ───────────── 복구·이동 ─────────────
  void _fail(ErrorCode code) {
    error = code;
    locating = false;
    _go(ScreenId.e, FlowState.error); // 실패한 단계 기억은 _onEnter(recover)가 한다
  }

  Future<void> _back() async {
    switch (screen) {
      case ScreenId.g:
        // 올리는 중이고 아직 새 사진을 받기 전이면(앞 사진·분석 결과가 그대로) 보던 단계로 (6-4 ㉡).
        // 새 사진을 받은 뒤에는 그 사진으로 맞추기(6-4b)를 거쳐야 하므로 단계로 바로 가지 않고 평소처럼 홈으로.
        if (_uploadNotReceived) {
          _endUpload();
          await _locate();
        } else {
          await _reset();
        }
      case ScreenId.gs:
        selectedId = null;
        _go(ScreenId.g, FlowState.idle);
      case ScreenId.gr:
        _go(ScreenId.gs, FlowState.idle);
      case ScreenId.cr:
        _go(ScreenId.cp, FlowState.idle); // 찍은 사진 → 권한 설명(촬영 버튼) 한 칸 뒤
      case ScreenId.ga || ScreenId.ca:
        _cancel();
      case ScreenId.rg || ScreenId.rc:
        _go(
          _scene(gallery: ScreenId.gr, camera: ScreenId.cr),
          FlowState.picked,
        );
      case ScreenId.d1 ||
          ScreenId.d2 ||
          ScreenId.d3 ||
          ScreenId.d4 ||
          ScreenId.d5:
        if (step > 0) {
          step--;
          await _locate();
        } else {
          _pendingId = null;
          locating = false;
          _go(
            _scene(gallery: ScreenId.rg, camera: ScreenId.rc),
            FlowState.identified,
          );
        }
      case ScreenId.share:
        // SHARE → P 한 칸 (11/22 결정 ㉮. 3-8은 "뒤로 = 들어온 단계"지만 11/14 결정 ⑤ "장면마다 한 칸씩"을 따름).
        // 같은 공유 단계 안이라 "확인함"은 남는다.
        _go(ScreenId.p, state);
      case ScreenId.p:
        await _leaveShare(); // P → 들어온 곳 (3-8)
      case ScreenId.history:
        // 펼쳐 보는 중이면 목록으로, 목록이면 홈으로 (한 칸씩)
        if (openedEntry != null) {
          openedEntry = null;
        } else {
          await _reset();
        }
      default:
        await _reset();
    }
  }

  /// 세션 끝: 대기(H)로 돌아가며 앱 복사본을 지운다.
  Future<void> _reset() async {
    _pendingId = null;
    _slowTimer?.cancel();
    await _releasePicked();
    input = null;
    galleryItems = const [];
    selectedId = null;
    result = null;
    availableActions = const [];
    action = null;
    step = 0;
    target = null;
    stepHint = null;
    locating = false;
    error = null;
    slow = false;
    _shareConfirmed = false;
    _historySaved = false;
    _endUpload();
    _failedStage = null;
    _deniedInput = null;
    _go(ScreenId.h, FlowState.idle);
  }

  /// 화면을 바꾼다. 단계까지 바뀌면 나가는 단계를 정리하고 들어가는 단계를 준비한다 (6-2, 6-4 6번).
  /// 같은 단계 안의 이동(G → GS, D1 → D2)에서는 아무것도 하지 않는다.
  void _go(ScreenId s, FlowState st) {
    final from = screen.stage;
    final to = s.stage;
    screen = s;
    state = st;
    if (from != to) {
      _onExit(from);
      _onEnter(to, from: from);
    }
  }

  // ───────────── 단계에 들어갈 때·나갈 때 (시스템설계_최종 3-1 "들어갈 때 준비 / 나갈 때 정리") ─────────────
  //
  // 여기에는 바로 끝나는 일(값 바꾸기, 타이머 멈추기)만 둔다.
  // 파일 삭제처럼 기다려야 하는 일은 _go가 기다릴 수 없어서 _reset·_retake·_confirm에 둔다 (협업규격 3.4 호출 시점).
  // switch에 default가 없어 단계가 새로 생기면 컴파일 오류로 빠진 갈래를 알려 준다.

  void _onExit(Stage stage) {
    switch (stage) {
      case Stage.analyze:
        // 3-4 나갈 때: 타이머 정지. 요청 번호도 버려서 늦게 온 응답은 무시된다 (계약 v1 결정 3).
        _pendingId = null;
        _slowTimer?.cancel();
        slow = false;
      case Stage.share:
        // 공유할 내용은 공유 단계에서만 쓴다 (가린 값이 흐름 메모리에 오래 남지 않게)
        shareDraft = null;
      case Stage.records:
        // 기록 화면의 값은 그 화면에서만 쓴다. 떠날 때 비워서 다음에 들어오면 새로 읽는다.
        historyItems = const [];
        openedEntry = null;
        mapRevision = null;
      case Stage.ready:
      case Stage.waiting:
      case Stage.input:
      case Stage.choose:
      case Stage.guide:
      case Stage.finish:
      case Stage.recover:
      case Stage.overlay:
        break; // 아직 할 일 없음
    }
  }

  void _onEnter(Stage stage, {required Stage from}) {
    switch (stage) {
      case Stage.recover:
        // 3-9: 어디서 왔는지 기억한다 → 진행 칸을 그 단계에 멈춘다.
        _failedStage = from;
      case Stage.share:
        // 기능별_검토_결론 5장: 공유 단계에 들어올 때마다 "확인함"을 지운다 → P를 다시 거쳐야 보낼 수 있다.
        _shareConfirmed = false;
      case Stage.ready:
      case Stage.waiting: // 세션 비우기·복사본 삭제는 _reset이 한다 (기다려야 하는 일)
      case Stage.input:
      case Stage.analyze:
      case Stage.choose:
      case Stage.guide:
      case Stage.finish:
      case Stage.records:
      case Stage.overlay:
        break; // 아직 할 일 없음
    }
  }

  static ScreenId _stepScreen(int i) => const [
    ScreenId.d1,
    ScreenId.d2,
    ScreenId.d3,
    ScreenId.d4,
    ScreenId.d5,
  ][i.clamp(0, 4)];

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }
}
