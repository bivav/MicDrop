package com.bivav.micdrop.app

import android.content.Context
import com.bivav.micdrop.core.generated.Strings

/** Which build this is: "MicDrop 0.2.0 (59a1c81)", or without the commit when it wasn't known. Gradle writes that one down. */
internal fun Context.nameOfBuild(): String {
    val version = packageManager.getPackageInfo(packageName, 0).versionName.orEmpty()
    val commit = assets.open("commit.txt").bufferedReader().use { it.readText().trim() }
    return if (commit.isEmpty()) Strings.Settings.bottom(version) else Strings.Settings.bottomBuilt(version, commit)
}
