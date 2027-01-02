import javax.inject.Inject
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

// The version every app uses. 1.2.3 becomes 10203, which must grow with every release.
val version = rootDir.resolve("../../VERSION").readText().trim()
val versionParts = version.split(".").map(String::toInt)

android {
    namespace = "com.bivav.micdrop"
    compileSdk { version = release(37) }

    defaultConfig {
        applicationId = "com.bivav.micdrop" // never change it: phones would see another app
        minSdk = 35 // Android 15
        targetSdk = 36
        versionCode = versionParts[0] * 10_000 + versionParts[1] * 100 + versionParts[2]
        versionName = version
        testInstrumentationRunner = "com.bivav.micdrop.PretendRunner"
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
        debug {
            applicationIdSuffix = ".debug" // can stand beside the released app
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures { compose = true }

    // Mapped into memory from inside the APK, so it must not be compressed.
    androidResources { noCompress += "bin" }

    lint {
        warningsAsErrors = true
        abortOnError = true
        // New versions come out all the time. They are taken on purpose, not because a check turned red overnight.
        disable += setOf("AndroidGradlePluginVersion", "GradleDependency", "NewerVersionAvailable", "OldTargetApi")
    }

    packaging { resources.excludes += "META-INF/{AL2.0,LGPL2.1}" }
}

kotlin {
    compilerOptions {
        jvmTarget = JvmTarget.JVM_17
        allWarningsAsErrors = true
    }
}

/** Puts one shared file among the app's assets. */
abstract class CopyAsset : DefaultTask() {
    @get:InputFile abstract val file: RegularFileProperty
    @get:OutputDirectory abstract val folder: DirectoryProperty

    @TaskAction fun copy() {
        val from = file.get().asFile
        from.copyTo(folder.get().file(from.name).asFile, overwrite = true)
    }
}

val copyWords = tasks.register<CopyAsset>("copyWords") { file = rootDir.resolve("../../shared/data/swipe-words.bin") }
/** The licences travel with the app, as they ask for. */
abstract class CopyLicences : DefaultTask() {
    @get:InputFiles abstract val files: ConfigurableFileCollection
    @get:OutputDirectory abstract val folder: DirectoryProperty

    @TaskAction fun copy() = files.forEach { it.copyTo(folder.get().file("licenses/${it.name}").asFile, overwrite = true) }
}

val copyLicences = tasks.register<CopyLicences>("copyLicences") {
    files.from(listOf("LICENSE", "THIRD-PARTY.md", "licenses/Apache-2.0.txt").map { rootDir.resolve("../../$it") })
}

/** Which commit this is, for the end of Settings. */
abstract class WriteCommit : DefaultTask() {
    @get:Internal abstract val script: RegularFileProperty
    @get:OutputDirectory abstract val folder: DirectoryProperty
    @get:Inject abstract val programs: ExecOperations

    init { outputs.upToDateWhen { false } } // a commit changes no file that Gradle looks at

    @TaskAction fun write() = folder.get().file("commit.txt").asFile.outputStream().use { file ->
        programs.exec {
            commandLine("sh", script.get().asFile.path)
            standardOutput = file
        }
        Unit
    }
}

val writeCommit = tasks.register<WriteCommit>("writeCommit") { script = rootDir.resolve("../../tools/release/commit.sh") }
val copyScenes = tasks.register<CopyAsset>("copyScenes") { file = rootDir.resolve("../../shared/pictures/scenes.json") }
val copyOrders = tasks.register<CopyAsset>("copyOrders") { file = rootDir.resolve("../../shared/examples/orders.json") }

androidComponents {
    onVariants {
        it.sources.assets?.addGeneratedSourceDirectory(copyWords, CopyAsset::folder)
        it.sources.assets?.addGeneratedSourceDirectory(copyLicences, CopyLicences::folder)
        it.sources.assets?.addGeneratedSourceDirectory(writeCommit, WriteCommit::folder)
        it.androidTest?.sources?.assets?.addGeneratedSourceDirectory(copyScenes, CopyAsset::folder)
        it.androidTest?.sources?.assets?.addGeneratedSourceDirectory(copyOrders, CopyAsset::folder)
    }
}

dependencies {
    implementation(project(":core"))
    implementation(libs.coroutines.android)
    implementation(libs.core.ktx)
    implementation(libs.customview)
    implementation(libs.recyclerview)
    implementation(libs.activity.compose)
    implementation(libs.lifecycle.compose)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.material3)
    implementation(libs.compose.ui)

    testImplementation(libs.kotlin.test)
    testImplementation(libs.coroutines.test)

    androidTestImplementation(platform(libs.compose.bom))
    androidTestImplementation(libs.compose.ui.test)
    androidTestImplementation(libs.kotlin.test)
    androidTestImplementation(libs.test.runner)
    androidTestImplementation(libs.test.junit)
}
