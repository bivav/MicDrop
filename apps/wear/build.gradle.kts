import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.android.application)
}

// The same version as the phones. A watch app is published beside the phone's, as its own APK.
val version = rootDir.resolve("../../VERSION").readText().trim()
val versionParts = version.split(".").map(String::toInt)

android {
    namespace = "com.bivav.micdrop.wear"
    compileSdk { version = release(37) }

    defaultConfig {
        // The phone's, as Wear OS only lets an app talk to the phone's app of the same name and signature.
        applicationId = "com.bivav.micdrop"
        minSdk = 33 // Wear OS 4: every Galaxy Watch from the 4 on
        targetSdk = 36
        versionCode = 1_000_000 + versionParts[0] * 10_000 + versionParts[1] * 100 + versionParts[2] // above the phone's
        versionName = version
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
        debug {
            applicationIdSuffix = ".debug" // as the phone's, so the debug apps find each other
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    lint {
        warningsAsErrors = true
        abortOnError = true
        disable += setOf("AndroidGradlePluginVersion", "GradleDependency", "NewerVersionAvailable", "OldTargetApi")
    }
}

/** Mochi (its drawing and its drop) and the icons are the phone's own: they are taken from where they are, as they are. */
abstract class PhoneCode : DefaultTask() {
    @get:InputFiles abstract val files: ConfigurableFileCollection
    @get:Internal abstract val from: DirectoryProperty
    @get:OutputDirectory abstract val folder: DirectoryProperty

    @TaskAction fun copy() {
        val into = folder.get().asFile
        into.deleteRecursively()
        val root = from.get().asFile
        files.forEach { it.copyTo(into.resolve(it.relativeTo(root)), overwrite = true) }
    }
}

val phoneCode = tasks.register<PhoneCode>("phoneCode") {
    val root = rootDir.resolve("app/src/main/kotlin")
    from = root
    files.from(fileTree(root) { include("com/bivav/micdrop/mochi/*.kt", "com/bivav/micdrop/Icons.kt") })
}

androidComponents {
    onVariants { variant -> variant.sources.kotlin?.addGeneratedSourceDirectory(phoneCode, PhoneCode::folder) }
}

kotlin {
    compilerOptions {
        jvmTarget = JvmTarget.JVM_17
        allWarningsAsErrors = true
    }
}

dependencies {
    implementation(project(":core"))
    implementation(libs.core.ktx)
    implementation(libs.coroutines.android)
    implementation(libs.wearable) // MicDrop on the phone writes: shared/features/wear.md
    constraints {
        // The phone's versions, so both apps use the same downloads (gradle/verification-metadata.xml).
        val lifecycle = libs.versions.lifecycle.get()
        implementation("androidx.lifecycle:lifecycle-runtime:$lifecycle")
        implementation("androidx.lifecycle:lifecycle-common:$lifecycle")
        implementation(libs.fragment) // the link's own is too old for lint
    }
    testImplementation(libs.kotlin.test)
    testImplementation(libs.coroutines.test)
}
