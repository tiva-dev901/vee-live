plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android Gradle plugin.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.veelive.vee_live"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.veelive.vee_live.verify"
        manifestPlaceholders["veeAppLabel"] = "Vee Build Verification"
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
        if (providers.gradleProperty("veeArm64Only").orNull == "true") {
            ndk { abiFilters.add("arm64-v8a") }
        } else if (providers.gradleProperty("veeX64Only").orNull == "true") {
            ndk { abiFilters.add("x86_64") }
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
            if (providers.gradleProperty("veeArm64Only").orNull == "true") {
                excludes.add("lib/armeabi-v7a/**")
                excludes.add("lib/x86/**")
                excludes.add("lib/x86_64/**")
            } else if (providers.gradleProperty("veeX64Only").orNull == "true") {
                excludes.add("lib/arm64-v8a/**")
                excludes.add("lib/armeabi-v7a/**")
                excludes.add("lib/x86/**")
            } else if (providers.gradleProperty("veeArmOnly").orNull == "true") {
                excludes.add("lib/x86/**")
                excludes.add("lib/x86_64/**")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = providers.gradleProperty("veeShrinkReviewApk").orNull == "true"
            isShrinkResources = isMinifyEnabled
            proguardFile("proguard-rules.pro")
            signingConfig = null
        }
    }
}


flutter {
    source = "../.."
}
