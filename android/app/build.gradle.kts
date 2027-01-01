// Android-App. AGP 9 bringt Kotlin selbst mit (built-in Kotlin), daher kein kotlin-android-Plugin.
plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "com.greg.skitracker"
    // Compose 1.13 braucht mindestens Android 37.1 zum Kompilieren (Ziel bleibt 36).
    compileSdk {
        version = release(37) { minorApiLevel = 2 }
    }

    defaultConfig {
        // Wie auf iOS die Bundle-ID: NIE ändern, sonst gilt die App als neue App und die Daten sind weg.
        applicationId = "com.greg.skitracker"
        minSdk = 29
        targetSdk = 36
        // Version steht in AppVersion.kt (eine Quelle für Anzeige und Paket), siehe android/CLAUDE.md.
        versionCode = 15600
        versionName = "5.07"
        // Nur 64-Bit-Handys und der Emulator (MapLibre bringt sonst ~50 MB Bibliotheken mit).
        ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            // Derselbe Schlüssel wie bei den früheren Debug-Fassungen, sonst ließe sich die App nicht mehr als Update installieren.
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
    }

    // Gemeinsame Daten aus der iOS-App (Karten, Skigebiet, Replays) direkt als Assets, nicht kopiert:
    // Map/…, Resorts/ischgl/…, Replays/…
    sourceSets {
        getByName("main") {
            assets.srcDirs(rootProject.file("../ios/Skitracker/Resources"))
        }
    }

    androidResources {
        // PMTiles und JPG nicht komprimieren (werden beim ersten Start in den App-Speicher kopiert).
        noCompress += listOf("pmtiles", "pbf", "jpg", "hwt")
    }
}

dependencies {
    implementation(project(":core"))

    implementation(libs.androidx.core.ktx)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.maplibre.android)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)

    // KI-Technikanalyse: filmen, Datenleiste ins Video rechnen, abspielen
    implementation(libs.androidx.camera.camera2)
    implementation(libs.androidx.camera.lifecycle)
    implementation(libs.androidx.camera.video)
    implementation(libs.androidx.camera.view)
    implementation(libs.androidx.media3.transformer)
    implementation(libs.androidx.media3.effect)
    implementation(libs.androidx.media3.exoplayer)
    implementation(libs.androidx.media3.ui)

    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.ui.graphics)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.material.icons)
    debugImplementation(libs.androidx.compose.ui.tooling)

    testImplementation(libs.junit)
}
