import org.jetbrains.kotlin.gradle.dsl.JvmTarget

// Reine Kotlin-Logik (Gegenstück zu ios/Skitracker/Core).
// Harte Regel: hier KEINE Android-, Compose- oder sonstigen Framework-Abhängigkeiten.
plugins {
    alias(libs.plugins.kotlin.jvm)
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

dependencies {
    testImplementation(libs.kotlin.test)
    testImplementation(libs.junit)
}
