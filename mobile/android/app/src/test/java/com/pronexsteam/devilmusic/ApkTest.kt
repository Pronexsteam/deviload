package com.pronexsteam.devilmusic

import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File
import java.lang.reflect.InvocationTargetException

/** A finished APK read by Android's own package parsers: `APK=... gradle testDebugUnitTest --tests '*ApkTest*'`. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33, 34, 35], application = android.app.Application::class)
class ApkTest {
    @Test fun androidReadsThePackage() {
        val path = System.getenv("APK"); assumeTrue(path != null)
        for (name in path!!.split(";")) {
            val file = File(name)
            fun attempt(what: String, work: () -> Any?) { try { println("${android.os.Build.VERSION.SDK_INT} ${file.name} $what: ok ${work()}") } catch (error: Throwable) {
                val cause = (error as? InvocationTargetException)?.targetException ?: error
                println("${android.os.Build.VERSION.SDK_INT} ${file.name} $what: FAILED $cause"); if (what == "whole") throw cause
            } }
            val old = Class.forName("android.content.pm.PackageParser")
            attempt("whole") { old.getMethod("parsePackage", File::class.java, Int::class.java).invoke(old.getConstructor().newInstance(), file, 0) }
            attempt("lite") {
                val types = Class.forName("android.content.pm.parsing.result.ParseTypeImpl")
                val input = types.getMethod("forDefaultParsing").invoke(null)
                val result = Class.forName("android.content.pm.parsing.ApkLiteParseUtils").methods.first { it.name == "parsePackageLite" && it.parameterCount == 3 }.invoke(null, input, file, 0)
                val kind = Class.forName("android.content.pm.parsing.result.ParseResult")
                check(kind.getMethod("isSuccess").invoke(result) as Boolean) { "code ${kind.getMethod("getErrorCode").invoke(result)} ${kind.getMethod("getErrorMessage").invoke(result)}" }
                "accepted"
            }
        }
    }
}
