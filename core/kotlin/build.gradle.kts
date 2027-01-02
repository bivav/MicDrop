import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    `java-library`
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    explicitApi()
    compilerOptions {
        jvmTarget = JvmTarget.JVM_17
        allWarningsAsErrors = true
    }
}

/** Made with numbers, for the ear. The app's tests on a phone play them as well. */
sourceSets.test { kotlin.srcDir("src/sounds/kotlin") }

dependencies {
    api(libs.coroutines.core)
    api(libs.okhttp)
    implementation(libs.serialization.json)
    testImplementation(libs.kotlin.test)
    testImplementation(libs.coroutines.test)
    testImplementation(libs.okhttp.mockwebserver)
}

tasks.test {
    inputs.dir("../../shared/examples")
    inputs.dir("../../shared/data")
    systemProperty("shared", file("../../shared").path)
    // Set by tools/swipe/compare.
    providers.gradleProperty("swipes").orNull?.let {
        systemProperty("swipes", it)
        maxHeapSize = "4g"
    }
}
