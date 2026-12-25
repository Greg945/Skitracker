import org.jetbrains.kotlin.gradle.dsl.JvmTarget

// Reine Kotlin-Logik (Gegenstück zu ios/Skitracker/Core).
// Harte Regel: hier KEINE Android-, Compose- oder sonstigen Framework-Abhängigkeiten.
plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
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
    api(libs.kotlinx.serialization.json)
    api(libs.kotlinx.coroutines.core)

    testImplementation(libs.kotlin.test)
    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
    // Liest die WebP-Kacheln des Geländemodells in den Tests
    testRuntimeOnly(libs.imageio.webp)
}

// Die Replays der iOS-App sind die gemeinsamen Test-Daten beider Plattformen.
tasks.test {
    providers.gradleProperty("qrDump").orNull?.let { systemProperty("qrDump", it) }
    // Crew-Ablauf gegen einen echten Server (lokal: `cd ../server && npm run dev`)
    providers.gradleProperty("crewServer").orNull?.let { systemProperty("crewServer", it) }
    systemProperty("replayDir", rootProject.file("../ios/Skitracker/Resources/Replays").absolutePath)
    systemProperty("resortDir", rootProject.file("../ios/Skitracker/Resources/Resorts").absolutePath)
}
