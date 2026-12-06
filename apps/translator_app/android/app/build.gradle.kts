plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val llamaSource = rootProject.file("../../../third_party/llama.cpp/CMakeLists.txt")
check(llamaSource.isFile) { "Fetch the pinned llama.cpp source before building." }
val supportedAbis = mapOf("android-arm64" to "arm64-v8a", "android-x64" to "x86_64")
val requestedPlatforms = providers.gradleProperty("target-platform").orNull
    ?.split(",") ?: supportedAbis.keys.toList()
val requestedAbis = requestedPlatforms.mapNotNull(supportedAbis::get)
check(requestedAbis.isNotEmpty()) { "Lingora requires a 64-bit Android target." }
val splitPerAbi = providers.gradleProperty("split-per-abi").orNull.toBoolean()
check(!splitPerAbi || requestedAbis.size == requestedPlatforms.size) {
    "For split APKs, use --target-platform android-arm64,android-x64."
}

android {
    externalNativeBuild {
        cmake {
            path = rootProject.file("../../../native/ai_core/CMakeLists.txt")
            version = "3.22.1"
        }
    }
    namespace = "app.lingora.lingora_ai"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        externalNativeBuild {
            cmake {
                arguments += "-DANDROID_STL=c++_shared"
            }
        }
        if (!splitPerAbi) {
            ndk {
                abiFilters.addAll(requestedAbis)
            }
        }
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.lingora.lingora_ai"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.core:core:1.15.0")
    implementation("org.opencv:opencv:4.10.0")
}

flutter {
    source = "../.."
}
