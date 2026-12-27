plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Keep the isolated test entrypoint away from the daily app's storage.
val visualLab = System.getenv("TFT_VISUAL_LAB") == "1"
check(visualLab == (project.findProperty("target")?.toString()?.endsWith("visual_lab.dart") == true))
val updateTest = System.getenv("TFT_UPDATE_TEST") == "1"
check(updateTest || project.findProperty("target")?.toString()?.endsWith("update_trial.dart") != true)
val pairTest = System.getenv("TFT_PAIR_TEST") == "1"
check(pairTest || project.findProperty("target")?.toString()?.endsWith("device_pair.dart") != true) {
    "Build device_pair.dart with TFT_PAIR_TEST=1 to use its separate Android package."
}

check((System.getenv("TFT_M08") == "1") == (project.findProperty("target")?.toString()?.endsWith("m08_trial.dart") == true))

android {
    namespace = "dev.tablefortwo.table_for_two"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.tablefortwo.table_for_two"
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
        if (System.getenv("TFT_M08") == "1") {
            getByName("profile") {
                applicationIdSuffix = ".m08"
                signingConfig = signingConfigs.getByName("debug")
            }
        }
        if (project.findProperty("target")?.toString()?.endsWith("performance.dart") == true) {
            getByName("profile") {
                applicationIdSuffix = ".p01"
                signingConfig = signingConfigs.getByName("debug")
            }
        }
        debug {
            applicationIdSuffix = if (visualLab) ".visual" else if (updateTest) ".updatecheck" else if (pairTest) ".pair16" else ".debug"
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
