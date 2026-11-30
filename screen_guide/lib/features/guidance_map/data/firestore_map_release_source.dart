import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import 'package:screen_guide/features/guidance_map/data/map_release.dart';

/// Firebase 연결 값. **저장소에 넣지 않고** 빌드할 때 넘긴다:
///
/// ```
/// flutter run --dart-define-from-file=firebase_config.json
/// ```
///
/// `firebase_config.json`은 git에 올리지 않는다(공개 저장소). 값이 없으면 맵 갱신만 "오프라인"으로
/// 조용히 넘어가고, 앱의 나머지는 앱에 든 맵으로 그대로 동작한다.
abstract final class FirebaseConfig {
  static const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const messagingSenderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  );
  static const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const storageBucket = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
  );

  static bool get isSet =>
      apiKey.isNotEmpty &&
      appId.isNotEmpty &&
      messagingSenderId.isNotEmpty &&
      projectId.isNotEmpty;

  static FirebaseOptions get options => const FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: messagingSenderId,
    projectId: projectId,
    storageBucket: storageBucket,
  );
}

/// Firestore의 `feature_maps/latest` 문서에서 배포된 맵을 읽는다. ── 최정혁 (B01/B02)
///
/// - 읽기만 한다. 앱은 쓰지 않는다 (보안 규칙도 쓰기 금지, BE 6.2).
/// - 기기 캐시가 아니라 **서버에서만** 읽는다 (`Source.server`). 오프라인이면 [MapSourceUnavailable].
/// - Firebase는 처음 쓸 때 한 번 연결한다. Android의 `google-services.json`·Gradle 설정 없이 Dart로 연결한다.
class FirestoreMapReleaseSource implements MapReleaseSource {
  FirestoreMapReleaseSource({this.timeout = const Duration(seconds: 10)});

  static const collection = 'feature_maps';
  static const document = 'latest';

  final Duration timeout;

  @override
  Future<MapRelease?> latest() async {
    if (!FirebaseConfig.isSet) {
      throw const MapSourceUnavailable('Firebase 설정 없음 (dart-define)');
    }
    final DocumentSnapshot<Map<String, dynamic>> snap;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: FirebaseConfig.options)
            .timeout(timeout);
      }
      snap = await FirebaseFirestore.instance
          .collection(collection)
          .doc(document)
          .get(const GetOptions(source: Source.server))
          .timeout(timeout);
    } on TimeoutException {
      throw const MapSourceUnavailable('시간 초과');
    } on FirebaseException catch (e) {
      throw MapSourceUnavailable('Firebase ${e.code}');
    } catch (e) {
      throw MapSourceUnavailable('$e');
    }
    final data = snap.data();
    if (!snap.exists || data == null) return null; // 아직 배포된 맵이 없음
    return MapRelease.fromFields(data);
  }
}
