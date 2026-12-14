plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.leonida.viceradio"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.leonida.viceradio"
        minSdk = 26
        targetSdk = 35
        versionCode = 22
        versionName = "1.0.17"
        val scannerHost = (project.findProperty("VICE_SCANNER_HOST") as? String)?.trim().orEmpty()
        buildConfigField("String", "VICE_SCANNER_HOST", "\"$scannerHost\"")
        val modelManifestUrl = (project.findProperty("VICE_MODEL_MANIFEST_URL") as? String)?.trim().orEmpty()
        buildConfigField("String", "VICE_MODEL_MANIFEST_URL", "\"$modelManifestUrl\"")
        ndk {
            abiFilters += listOf("arm64-v8a", "armeabi-v7a")
        }
    }

    signingConfigs {
        create("release") {
            storeFile = file("../keystore/viceradio-release.jks")
            storePassword = System.getenv("VICERADIO_KEYSTORE_PASS") ?: "viceradio2026"
            keyAlias = System.getenv("VICERADIO_KEY_ALIAS") ?: "viceradio"
            keyPassword = System.getenv("VICERADIO_KEY_PASS") ?: "viceradio2026"
        }
    }

    buildTypes {
        val hasReleaseKeystore = file("../keystore/viceradio-release.jks").exists()
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
        debug {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation(platform("androidx.compose:compose-bom:2024.10.01"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.media3:media3-exoplayer:1.4.1")
    implementation("androidx.media3:media3-session:1.4.1")
    implementation("androidx.camera:camera-core:1.4.0")
    implementation("androidx.camera:camera-camera2:1.4.0")
    implementation("androidx.camera:camera-lifecycle:1.4.0")
    implementation("androidx.camera:camera-view:1.4.0")
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.20.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
