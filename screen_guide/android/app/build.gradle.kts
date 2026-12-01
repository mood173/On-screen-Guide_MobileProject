plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.screenguide.screen_guide"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.screenguide.screen_guide"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26   // ML Kit entity-extraction 16.0.0-beta6 요구 사항
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // 기기 계측 시험 (src/androidTest): 진짜 ML Kit로 분석기를 돌려 보는 확인용
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    // 계측 시험이 읽는 이미지: 설정 앱 캡처(docs/MinJun/map_capture/settings)와 체험 샘플(assets/samples).
    // 시험 APK에만 들어가고 앱 APK에는 들어가지 않는다.
    sourceSets {
        getByName("androidTest") {
            assets.srcDir("../../../docs/MinJun/map_capture")
            assets.srcDir("../../assets/samples")
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            // ML Kit가 R8로 깨지지 않게 keep 규칙 (N4)
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // 보고서 4.5: ML Kit 한국어 텍스트 인식(모델 내장)과 개체 추출(베타)
    implementation("com.google.mlkit:text-recognition-korean:16.0.1")
    implementation("com.google.mlkit:entity-extraction:16.0.0-beta6")
    // 기기 안 LLM 판단기 (LiteRtLmJudge). 첫 빌드에서 받은 버전으로 고정할 것 (Google Maven: com.google.ai.edge.litertlm)
    implementation("com.google.ai.edge.litertlm:litertlm-android:latest.release")
    // GuideLogic 단위 시험 (GuideLogicTest)
    testImplementation("junit:junit:4.13.2")
    // contract_fixtures/analyze/*.json 을 읽는 ChannelCodecTest 용 (Android의 org.json은 단위 시험에서 동작하지 않음, N3)
    testImplementation("com.google.code.gson:gson:2.11.0")
    // 계측 시험 (기기에서 실제 OCR·개체 추출·정규식 확인)
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
}
