package com.sentorr.sentorr

import android.os.Bundle
import android.os.Process
import android.util.Log
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.app.UiModeManager
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.pravera.flutter_foreground_task.service.ForegroundService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        const val ENGINE_ID = "main"
    }

    // Downloads and the torrent engine run in this engine's isolates. While
    // the download service holds the process up, the engine outlives the
    // activity, so dismissing the app keeps downloading and reopening it
    // reattaches to the running app. The playback service does the same
    // until the app is dismissed.
    override fun provideFlutterEngine(context: Context): FlutterEngine? =
        FlutterEngineCache.getInstance().get(ENGINE_ID)

    override fun shouldDestroyEngineWithHost(): Boolean =
        !isChangingConfigurations &&
            !ForegroundService.isRunningServiceState.value &&
            !MediaSessionHost.holding

    private val launchThemeMode by lazy { AppAppearance.savedThemeMode(this) }

    override fun getMetaData(): Bundle = Bundle(super.getMetaData() ?: Bundle()).apply {
        // Flutter replaces the launch theme during super.onCreate. Override its
        // normal theme too, without overriding the device's system brightness.
        putInt("io.flutter.embedding.android.NormalTheme", AppAppearance.normalTheme(launchThemeMode))
    }

    private var pip: PipController? = null
    private var appearance: AppAppearance? = null
    private var driveAuthorization: DriveAuthorization? = null

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        pip?.onUserLeaveHint()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pip?.onModeChanged(isInPictureInPictureMode)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        Log.i("SentorrLifecycle", "onCreate pid=${Process.myPid()} restored=${savedInstanceState != null}")
        setTheme(AppAppearance.launchTheme(launchThemeMode))
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Flutter's first frame continues from the splash. Android's own
            // exit animation would fade the logo out in between.
            splashScreen.setOnExitAnimationListener { it.remove() }
        }
    }

    override fun onResume() {
        super.onResume()
        Log.i("SentorrLifecycle", "onResume pid=${Process.myPid()}")
        MediaSessionHost.onResume()
    }

    override fun onPause() {
        Log.i("SentorrLifecycle", "onPause finishing=$isFinishing changingConfig=$isChangingConfigurations")
        super.onPause()
    }

    override fun onStop() {
        Log.i("SentorrLifecycle", "onStop finishing=$isFinishing changingConfig=$isChangingConfigurations")
        super.onStop()
        appearance?.onStop()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        driveAuthorization?.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        driveAuthorization?.dispose()
        driveAuthorization = null
        pip?.dispose()
        pip = null
        appearance?.dispose()
        appearance = null
        val destroyEngine = shouldDestroyEngineWithHost()
        Log.i("SentorrLifecycle", "onDestroy pid=${Process.myPid()} finishing=$isFinishing changingConfig=$isChangingConfigurations destroyEngine=$destroyEngine foregroundService=${ForegroundService.isRunningServiceState.value} mediaService=${MediaSessionHost.holding}")
        super.onDestroy()
        if (destroyEngine) FlutterEngineCache.getInstance().remove(ENGINE_ID)
        MediaSessionHost.detach(this, engineDestroyed = destroyEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        FlutterEngineCache.getInstance().put(ENGINE_ID, flutterEngine)
        driveAuthorization?.dispose()
        driveAuthorization = DriveAuthorization(this, flutterEngine.dartExecutor.binaryMessenger)
        pip?.dispose()
        pip = PipController(this, flutterEngine.dartExecutor.binaryMessenger)
        appearance?.dispose()
        appearance = AppAppearance(this, flutterEngine.dartExecutor.binaryMessenger)
        MediaSessionHost.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "sentorr/update_installer",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "installApk" -> {
                    val filePath = call.argument<String>("path")
                    if (filePath.isNullOrBlank()) {
                        result.error("invalid_path", "Missing prepared APK path.", null)
                        return@setMethodCallHandler
                    }
                    try {
                        openApkInstaller(File(filePath))
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("install_failed", error.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "sentorr/device",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "name" -> result.success(
                    Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME)
                        ?: Build.MODEL,
                )
                "isTv" -> {
                    val mode = getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
                    result.success(
                        mode.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
                            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                            packageManager.hasSystemFeature("android.software.leanback_only")
                    )
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun openApkInstaller(apk: File) {
        require(apk.isFile) { "The prepared APK is missing." }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            startActivity(
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName"),
                ),
            )
            return
        }

        val apkUri = FileProvider.getUriForFile(
            this,
            "$packageName.update_provider",
            apk,
        )
        startActivity(
            Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                data = apkUri
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
                putExtra(Intent.EXTRA_RETURN_RESULT, false)
            },
        )
    }
}
