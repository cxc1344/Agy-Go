plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "dev.agygo.agy_go"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.agygo.agy_go"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk { abiFilters += listOf("arm64-v8a") }
    }

    packaging {
        jniLibs.useLegacyPackaging = true
    }

    signingConfigs {
        create("release") {
            val keystorePath = System.getenv("AGY_KEYSTORE_PATH")
            if (keystorePath != null) {
                storeFile = file(keystorePath)
                // The keystore is PKCS12 (keytool default); pin the type so
                // AGP does not guess JKS from the .jks file name and fail to
                // recover the key at packageRelease time.
                storeType = "PKCS12"
                storePassword = System.getenv("AGY_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("AGY_KEY_ALIAS")
                keyPassword = System.getenv("AGY_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // CI injects the release keystore via AGY_KEYSTORE_* env vars
            // (GitHub Secrets). Without them, fall back to the debug key so
            // local builds still produce an installable APK.
            signingConfig = if (System.getenv("AGY_KEYSTORE_PATH") != null) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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
