package br.com.sumo.controle_sumo

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val updaterChannelName = "br.com.sumo.controle_sumo/app_updater"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canInstallApks" -> result.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                            packageManager.canRequestPackageInstalls()
                    )

                    "openInstallSettings" -> try {
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            )
                        )
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("settings_unavailable", "Não foi possível abrir as permissões de instalação.", null)
                    }

                    "getAppVersion" -> try {
                        @Suppress("DEPRECATION")
                        val info = packageManager.getPackageInfo(packageName, 0)
                        @Suppress("DEPRECATION")
                        val buildNumber = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            info.longVersionCode
                        } else {
                            info.versionCode.toLong()
                        }
                        result.success(
                            mapOf(
                                "versionName" to info.versionName,
                                "buildNumber" to buildNumber.toString()
                            )
                        )
                    } catch (error: Exception) {
                        result.error("version_unavailable", "Não foi possível ler a versão instalada.", null)
                    }

                    "installApk" -> try {
                        val path = call.argument<String>("path")
                            ?: throw IllegalArgumentException("Caminho do APK ausente.")
                        val apk = File(path)
                        require(apk.isFile && apk.extension.equals("apk", ignoreCase = true)) {
                            "Arquivo APK inválido."
                        }
                        val apkUri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            apk
                        )
                        val installIntent = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                            setDataAndType(apkUri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(installIntent)
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("install_failed", error.localizedMessage, null)
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
