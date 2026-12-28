#!/usr/bin/env bash
# «5-й стол» — генератор Android-проекта (WebView-обёртка дневника питания).
# Отличия от исходного репозитория: без лекарств и уведомлений, пакет com.pyatstol.app,
# название «5-й стол», мост AndroidAPI содержит только работу с файлами и выход.
set -e

mkdir -p app/src/main/assets
mkdir -p app/src/main/java/com/pyatstol/app
mkdir -p app/src/main/res/values

cat << 'EOF' > settings.gradle.kts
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
rootProject.name = "PyatStol"
include(":app")
EOF

cat << 'EOF' > build.gradle.kts
plugins {
    id("com.android.application") version "8.2.2" apply false
    id("org.jetbrains.kotlin.android") version "1.9.24" apply false
}
EOF

cat << 'EOF' > gradle.properties
org.gradle.jvmargs=-Xmx2048m -Dfile.encoding=UTF-8
android.useAndroidX=true
kotlin.code.style=official
EOF

cat << 'EOF' > app/build.gradle.kts
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.pyatstol.app"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.pyatstol.app"
        minSdk = 24
        targetSdk = 34
        versionCode = 1
        versionName = "1.0.0"
    }

    signingConfigs {
        getByName("debug") {
            storeFile = file("debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    buildTypes {
        debug {
            signingConfig = signingConfigs.getByName("debug")
        }
        release {
            isMinifyEnabled = false
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.12.0")
    implementation("androidx.appcompat:appcompat:1.6.1")
    implementation("androidx.webkit:webkit:1.10.0")
}
EOF

cat << 'EOF' > app/src/main/AndroidManifest.xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">

    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28" />

    <application
        android:allowBackup="true"
        android:icon="@mipmap/ic_launcher"
        android:roundIcon="@mipmap/ic_launcher_round"
        android:label="5-й стол"
        android:supportsRtl="true"
        android:theme="@style/Theme.App">

        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:configChanges="orientation|screenSize|keyboardHidden">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
EOF

cat << 'EOF' > app/src/main/res/values/themes.xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <style name="Theme.App" parent="Theme.AppCompat.DayNight.NoActionBar">
        <item name="android:windowBackground">#0F1216</item>
    </style>
</resources>
EOF

cat << 'EOF' > app/src/main/java/com/pyatstol/app/AndroidBridge.kt
package com.pyatstol.app

import android.app.Activity
import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.webkit.JavascriptInterface
import java.io.File

class AndroidBridge(private val activity: Activity) {

    private val filesDir = File(activity.filesDir, "appfiles").apply { if (!exists()) mkdirs() }

    @JavascriptInterface
    fun writeAppFile(name: String, content: String): Boolean {
        return try {
            File(filesDir, File(name).name).writeText(content)
            true
        } catch (e: Exception) {
            false
        }
    }

    @JavascriptInterface
    fun readAppFile(name: String): String {
        return try {
            val f = File(filesDir, File(name).name)
            if (f.exists()) f.readText() else ""
        } catch (e: Exception) {
            ""
        }
    }

    @JavascriptInterface
    fun listAppFiles(): String {
        val arr = org.json.JSONArray()
        filesDir.listFiles()?.forEach { f ->
            arr.put(org.json.JSONObject().apply {
                put("name", f.name)
                put("size", f.length())
                put("lastModified", f.lastModified())
            })
        }
        return arr.toString()
    }

    @JavascriptInterface
    fun deleteAppFile(name: String): Boolean {
        return try {
            File(filesDir, File(name).name).delete()
        } catch (e: Exception) {
            false
        }
    }

    @JavascriptInterface
    fun saveToDownloads(name: String, content: String): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= 29) {
                val cv = ContentValues()
                cv.put(android.provider.MediaStore.Downloads.DISPLAY_NAME, name)
                cv.put(android.provider.MediaStore.Downloads.MIME_TYPE, "application/json")
                val uri = activity.contentResolver.insert(
                    android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv)
                if (uri == null) false
                else {
                    val out = activity.contentResolver.openOutputStream(uri)
                    if (out == null) false
                    else {
                        out.write(content.toByteArray(Charsets.UTF_8))
                        out.close()
                        true
                    }
                }
            } else {
                val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                if (!dir.exists()) dir.mkdirs()
                File(dir, File(name).name).writeText(content)
                true
            }
        } catch (e: Exception) {
            false
        }
    }

    @JavascriptInterface
    fun exitApp(): Boolean {
        try {
            activity.finish()
        } catch (e: Exception) {}
        return true
    }
}
EOF

cat << 'EOF' > app/src/main/java/com/pyatstol/app/MainActivity.kt
package com.pyatstol.app

import android.annotation.SuppressLint
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity

class MainActivity : AppCompatActivity() {

    private lateinit var webView: WebView
    private var fileChooserCallback: ValueCallback<Array<Uri>>? = null
    private var splashView: View? = null
    private var splashShownAt = 0L
    private var splashHidden = false

    private val fileChooserLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
            fileChooserCallback?.let { callback ->
                callback.onReceiveValue(
                    WebChromeClient.FileChooserParams.parseResult(
                        result.resultCode, result.data
                    )
                )
            }
            fileChooserCallback = null
        }

    private fun hideSplash() {
        if (splashHidden) return
        splashHidden = true
        val v = splashView ?: return
        val delay = 800L - (android.os.SystemClock.uptimeMillis() - splashShownAt)
        v.postDelayed({
            v.animate().alpha(0f).setDuration(250).withEndAction {
                (v.parent as? ViewGroup)?.removeView(v)
            }.start()
        }, if (delay > 0) delay else 0)
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        // CRASH LOGGER: пишет стектрейс в «Загрузки» и во внешние файлы приложения
        try {
            val prevHandler = Thread.getDefaultUncaughtExceptionHandler()
            Thread.setDefaultUncaughtExceptionHandler { thread, e ->
                try {
                    val stack = android.util.Log.getStackTraceString(e)
                    if (android.os.Build.VERSION.SDK_INT >= 29) {
                        val cv = android.content.ContentValues()
                        cv.put(android.provider.MediaStore.Downloads.DISPLAY_NAME, "crash_log.txt")
                        cv.put(android.provider.MediaStore.Downloads.MIME_TYPE, "text/plain")
                        val uri = contentResolver.insert(
                            android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv)
                        if (uri != null) {
                            contentResolver.openOutputStream(uri)?.use { os ->
                                os.write(stack.toByteArray())
                            }
                        }
                    }
                    java.io.File(getExternalFilesDir(null), "crash_log.txt").writeText(stack)
                } catch (_: Throwable) {}
                prevHandler?.uncaughtException(thread, e)
            }
        } catch (_: Throwable) {}

        super.onCreate(savedInstanceState)

        webView = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.allowFileAccess = true
            webChromeClient = object : WebChromeClient() {
                override fun onShowFileChooser(
                    webView: WebView,
                    callback: ValueCallback<Array<Uri>>,
                    params: FileChooserParams
                ): Boolean {
                    fileChooserCallback?.onReceiveValue(null)
                    fileChooserCallback = callback
                    return try {
                        val intent = params.createIntent()
                        intent.type = "*/*"
                        fileChooserLauncher.launch(intent)
                        true
                    } catch (e: Exception) {
                        fileChooserCallback = null
                        false
                    }
                }
            }
            webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    hideSplash()
                }
            }
            addJavascriptInterface(AndroidBridge(this@MainActivity), "AndroidAPI")
        }

        setContentView(webView)

        // SPLASH: тёмный экран с иконкой и названием, скрывается после загрузки страницы
        try {
            splashShownAt = android.os.SystemClock.uptimeMillis()
            val root = window.decorView.findViewById<android.view.ViewGroup>(android.R.id.content)
            val dp = resources.displayMetrics.density
            val frame = FrameLayout(this)
            frame.setBackgroundColor(android.graphics.Color.parseColor("#0F1216"))
            frame.isClickable = true
            val col = LinearLayout(this)
            col.orientation = LinearLayout.VERTICAL
            col.gravity = Gravity.CENTER_HORIZONTAL
            val iv = ImageView(this)
            iv.setImageResource(R.mipmap.ic_launcher)
            val ivlp = LinearLayout.LayoutParams((96 * dp).toInt(), (96 * dp).toInt())
            ivlp.bottomMargin = (18 * dp).toInt()
            col.addView(iv, ivlp)
            val tv = TextView(this)
            tv.text = "5-й стол"
            tv.setTextColor(android.graphics.Color.WHITE)
            tv.textSize = 22f
            col.addView(tv)
            val dv = TextView(this)
            dv.text = "Разработчик: alekseevic4-cmyk"
            dv.setTextColor(android.graphics.Color.parseColor("#9AA3AD"))
            dv.textSize = 13f
            val dvlp = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
            dvlp.topMargin = (6 * dp).toInt()
            col.addView(dv, dvlp)
            val pb = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal)
            pb.isIndeterminate = true
            val pblp = LinearLayout.LayoutParams((160 * dp).toInt(), (10 * dp).toInt())
            pblp.topMargin = (22 * dp).toInt()
            col.addView(pb, pblp)
            val collp = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
            collp.gravity = Gravity.CENTER
            frame.addView(col, collp)
            root.addView(
                frame,
                ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
                )
            )
            splashView = frame
            android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(
                { hideSplash() }, 3000L)
        } catch (_: Throwable) {}

        webView.loadUrl("file:///android_asset/index.html")
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (this::webView.isInitialized && webView.canGoBack()) webView.goBack()
        else super.onBackPressed()
    }
}
EOF

echo "«5-й стол»: проект создан (без лекарств и уведомлений), пакет com.pyatstol.app, Kotlin 1.9.24, AGP 8.2.2, Gradle 8.10.2"
