// Android-App. AGP 9 bringt Kotlin selbst mit (built-in Kotlin), daher kein kotlin-android-Plugin.
plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "com.greg.skitracker"
    compileSdk = 36

    defaultConfig {
        // Wie auf iOS die Bundle-ID: NIE ändern, sonst gilt die App als neue App und die Daten sind weg.
        applicationId = "com.greg.skitracker"
        minSdk = 29
        targetSdk = 36
        // Version steht in AppVersion.kt (eine Quelle für Anzeige und Paket), siehe android/CLAUDE.md.
        versionCode = 2
        versionName = "0.1"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
    }
}

dependencies {
    implementation(project(":core"))

    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)

    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.ui.graphics)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.material.icons)
    debugImplementation(libs.androidx.compose.ui.tooling)

    testImplementation(libs.junit)
}
