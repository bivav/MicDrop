pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode = RepositoriesMode.FAIL_ON_PROJECT_REPOS
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "MicDrop"
include(":app", ":core")
// Plain Kotlin, shared with a later desktop app.
project(":core").projectDir = file("../../core/kotlin")
