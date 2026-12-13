package work.shuyo.app

import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest

object AppUpdater {
    private const val UPDATES_DIR = "updates"

    fun supportedAbis(): List<String> = Build.SUPPORTED_ABIS?.toList() ?: emptyList()

    fun canRequestPackageInstalls(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return context.packageManager.canRequestPackageInstalls()
    }

    fun verifyApk(
        context: Context,
        filePath: String,
        expectedSha256: String,
    ): Map<String, Any> {
        val updatesRoot = File(context.cacheDir, UPDATES_DIR).canonicalFile
        val apkFile = File(filePath).canonicalFile
        if (!apkFile.path.startsWith(updatesRoot.path + File.separator) || !apkFile.isFile) {
            return fail("invalid_path", "安装包路径无效")
        }

        val normalizedExpected = expectedSha256.trim().lowercase()
        if (!Regex("^[0-9a-f]{64}$").matches(normalizedExpected)) {
            return fail("missing_sha256", "缺少有效的校验信息")
        }

        val actualSha256 = try {
            computeSha256(apkFile)
        } catch (_: Exception) {
            return fail("hash_read_failed", "无法读取安装包进行校验")
        }
        if (actualSha256 != normalizedExpected) {
            return fail("sha256_mismatch", "安装包校验未通过，文件可能不完整")
        }

        val pm = context.packageManager
        val archiveInfo = readArchivePackageInfo(pm, apkFile.path)
            ?: return fail("invalid_apk", "安装包格式无效或已损坏")

        if (archiveInfo.packageName != context.packageName) {
            return fail("package_mismatch", "安装包应用标识不匹配")
        }

        val installedInfo = readInstalledPackageInfo(pm, context.packageName)
            ?: return fail("installed_info_missing", "无法读取当前应用信息")

        if (versionCodeOf(archiveInfo) <= versionCodeOf(installedInfo)) {
            return fail("downgrade_blocked", "安装包版本不高于当前已安装版本")
        }

        val installedDigests = signingDigests(installedInfo)
        val archiveDigests = signingDigests(archiveInfo)
        if (installedDigests.isEmpty() || archiveDigests.isEmpty() || installedDigests != archiveDigests) {
            return fail("signature_mismatch", "安装包签名与当前应用不一致")
        }

        return mapOf("ok" to true)
    }

    fun installApk(context: Context, filePath: String): Boolean {
        val updatesRoot = File(context.cacheDir, UPDATES_DIR).canonicalFile
        val apkFile = File(filePath).canonicalFile
        if (!apkFile.path.startsWith(updatesRoot.path + File.separator) || !apkFile.isFile) {
            return false
        }
        val uri = FileProvider.getUriForFile(
            context,
            "${context.packageName}.update_file_provider",
            apkFile,
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
        return true
    }

    fun cleanupCachedApks(context: Context, keepFilename: String?): Int {
        val updatesRoot = File(context.cacheDir, UPDATES_DIR)
        if (!updatesRoot.exists() || !updatesRoot.isDirectory) return 0
        var removed = 0
        for (entry in updatesRoot.listFiles() ?: emptyArray()) {
            if (!entry.isFile) continue
            if (keepFilename != null && entry.name == keepFilename) continue
            if (entry.delete()) removed++
        }
        return removed
    }

    private fun fail(code: String, message: String): Map<String, Any> = mapOf(
        "ok" to false,
        "code" to code,
        "message" to message,
    )

    private fun computeSha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read <= 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    @Suppress("DEPRECATION")
    private fun readArchivePackageInfo(pm: PackageManager, path: String): PackageInfo? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageArchiveInfo(
                path,
                PackageManager.PackageInfoFlags.of(PackageManager.GET_SIGNING_CERTIFICATES.toLong()),
            )
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            pm.getPackageArchiveInfo(path, PackageManager.GET_SIGNING_CERTIFICATES)
        } else {
            pm.getPackageArchiveInfo(path, PackageManager.GET_SIGNATURES)
        }
    }

    @Suppress("DEPRECATION")
    private fun readInstalledPackageInfo(pm: PackageManager, pkg: String): PackageInfo? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(
                    pkg,
                    PackageManager.PackageInfoFlags.of(PackageManager.GET_SIGNING_CERTIFICATES.toLong()),
                )
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pm.getPackageInfo(pkg, PackageManager.GET_SIGNING_CERTIFICATES)
            } else {
                pm.getPackageInfo(pkg, PackageManager.GET_SIGNATURES)
            }
        } catch (_: Exception) {
            null
        }
    }

    @Suppress("DEPRECATION")
    private fun versionCodeOf(info: PackageInfo): Long {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            info.versionCode.toLong()
        }
    }

    @Suppress("DEPRECATION")
    private fun signingDigests(info: PackageInfo): Set<String> {
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = info.signingInfo
            if (signingInfo == null) {
                emptyArray()
            } else if (signingInfo.hasMultipleSigners()) {
                signingInfo.apkContentsSigners
            } else {
                signingInfo.signingCertificateHistory
            }
        } else {
            info.signatures ?: emptyArray()
        }
        return signatures.map { sig ->
            val digest = MessageDigest.getInstance("SHA-256").digest(sig.toByteArray())
            digest.joinToString("") { "%02x".format(it) }
        }.toSet()
    }
}
