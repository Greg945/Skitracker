pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "Skitracker"

// :core  = reine Kotlin-Logik ohne Android (Gegenstück zu ios/Skitracker/Core), mit JVM-Tests.
// :app   = Android-App (Compose, Sensoren, Speicher, Karte).
include(":core")
include(":app")
