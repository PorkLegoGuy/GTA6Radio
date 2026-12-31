plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// One full-feature phone APK supports both ARM architectures. Models are imported separately.
val supportedAbis = listOf("arm64-v8a", "armeabi-v7a")

fun findTool(name: String): File? = (System.getenv("PATH").orEmpty().split(File.pathSeparator)
    + listOf("/opt/homebrew/bin", "/usr/local/bin"))
    .map { File(it, name) }.firstOrNull { it.isFile && it.canExecute() }

val python = findTool("python3")
val webp = findTool("cwebp")
val artworkScript = rootProject.file("../scripts/prepare_client_artwork.py")
val compactArtwork = python != null && webp != null && artworkScript.isFile
val compactAssetDir = layout.buildDirectory.dir("generated/compactAssets")
if (compactArtwork) {
    val prepareCompactAssets = tasks.register<Exec>("prepareCompactAssets") {
        val source = file("src/main/assets")
        inputs.dir(source)
        inputs.file(artworkScript)
        inputs.file(requireNotNull(webp))
        outputs.dir(compactAssetDir)
        commandLine(requireNotNull(python), artworkScript, source, compactAssetDir.get().asFile,
            "android", "Release", "--encoder", webp)
    }
    tasks.matching { it.name == "preReleaseBuild" }.configureEach { dependsOn(prepareCompactAssets) }
}

android {
    namespace = "com.leonida.viceradio"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.leonida.viceradio"
        minSdk = 26
        targetSdk = 35
        testInstrumentationRunner = "android.test.InstrumentationTestRunner"
        versionCode = 26
        versionName = "1.0.19"
        val scannerHost = (project.findProperty("VICE_SCANNER_HOST") as? String)?.trim().orEmpty()
        buildConfigField("String", "VICE_SCANNER_HOST", "\"$scannerHost\"")
        ndk { abiFilters += supportedAbis }
    }

    if (compactArtwork) {
        sourceSets {
            getByName("main").assets.setSrcDirs(emptyList<File>())
            getByName("debug").assets.srcDir("src/main/assets")
            getByName("release").assets.srcDir(compactAssetDir)
        }
    }

    sourceSets {
        getByName("main").assets.srcDir(rootProject.file("../GTA6Radio/Resources/VehicleLogos"))
    }

    // Optional local PCM pack. Only the four named files can enter the APK.
    providers.gradleProperty("VICE_SCANNER_CUES").orNull?.takeIf { it.isNotBlank() }?.let { path ->
        val output = layout.buildDirectory.dir("generated/scannerAudio")
        val files = listOf("focus.wav", "scan.wav", "lock.wav", "dismiss.wav").map { file(path).resolve(it) }
        require(files.all { it.isFile }) { "Incomplete scanner audio pack" }
        val prepareCues = tasks.register<Sync>("prepareScannerCues") {
            into(output)
            from(files) { into("ScannerCues") }
        }
        sourceSets.getByName("main").assets.srcDir(output)
        tasks.named("preBuild").configure { dependsOn(prepareCues) }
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
            buildConfigField("boolean", "COMPACT_ARTWORK", compactArtwork.toString())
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
            buildConfigField("boolean", "COMPACT_ARTWORK", "false")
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
    androidTestCompileOnly(files(android.sdkDirectory.resolve("platforms/android-35/optional/android.test.base.jar")))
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
