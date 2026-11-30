package dev.agygo.runtime

import android.content.Context
import io.flutter.FlutterInjector
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.security.DigestInputStream
import java.security.MessageDigest

class AgyRuntimeInstaller(private val context: Context) {
    data class Manifest(
        val runtimeVersion: String,
        val abi: String,
        val archive: String,
        val sha256: String,
        val bytes: Long,
        val uncompressedBytes: Long,
    )

    val runtimeDir = File(context.filesDir, "runtime")
    val rootfs = File(runtimeDir, "rootfs")

    /**
     * The runtime payload is declared as Flutter assets in pubspec.yaml, so it
     * lands inside the APK under flutter_assets/assets/... — a raw
     * assets.open("runtime/...") never finds it. Resolve the real key through
     * Flutter's loader, falling back to the raw path for plain Android assets.
     */
    private fun openAsset(path: String): InputStream {
        val key = runCatching {
            FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/$path")
        }.getOrDefault("flutter_assets/assets/$path")
        return try {
            context.assets.open(key)
        } catch (missing: IOException) {
            context.assets.open(path)
        }
    }

    val manifest: Manifest by lazy {
        val raw = openAsset("runtime/manifest.json").bufferedReader().use { it.readText() }
        val json = JSONObject(raw)
        Manifest(
            runtimeVersion = json.getString("runtimeVersion"),
            abi = json.getString("abi"),
            archive = json.getString("archive"),
            sha256 = json.getString("sha256"),
            bytes = json.getLong("bytes"),
            uncompressedBytes = json.optLong("uncompressedBytes", 700L * 1024 * 1024),
        )
    }

    private val staging = File(runtimeDir, "staging")
    private val retired = File(runtimeDir, "rootfs.old")
    private val homeCarry = File(runtimeDir, "home.carry")
    private val versionFile = File(runtimeDir, "rootfs.version")

    fun installedVersion(): String? =
        if (validPayload(rootfs) && versionFile.isFile) versionFile.readText().trim().ifEmpty { null } else null

    fun isInstalled(): Boolean = installedVersion() == manifest.runtimeVersion

    fun install(onProgress: (Long, Long) -> Unit) {
        val current = manifest
        if (isInstalled()) {
            onProgress(current.bytes, current.bytes)
            return
        }
        if (recoverInterruptedActivation()) {
            onProgress(current.bytes, current.bytes)
            return
        }
        runtimeDir.mkdirs()
        val required = current.uncompressedBytes * 6 / 5 + 64L * 1024 * 1024
        check(runtimeDir.usableSpace >= required) {
            "Insufficient storage: need approximately ${required / 1024 / 1024} MiB"
        }
        verifyArchive(current)
        staging.deleteRecursively()
        check(staging.mkdirs()) { "Unable to create runtime staging directory" }
        try {
            var lastReport = 0L
            val extractor = AgyTarExtractor(staging) { bytes ->
                if (bytes - lastReport >= 512 * 1024 || bytes == current.bytes) {
                    lastReport = bytes
                    onProgress(bytes.coerceAtMost(current.bytes), current.bytes)
                }
            }
            openAsset(current.archive).use { extractor.extractGzip(it) }
            check(validPayload(staging)) { "Rootfs payload is incomplete after extraction" }
            activate(current.runtimeVersion)
            onProgress(current.bytes, current.bytes)
        } catch (error: Throwable) {
            versionFile.delete()
            throw error
        }
    }

    private fun verifyArchive(current: Manifest) {
        val digest = MessageDigest.getInstance("SHA-256")
        DigestInputStream(openAsset(current.archive), digest).use { input ->
            val buffer = ByteArray(64 * 1024)
            while (input.read(buffer) >= 0) {
                // Hash the exact bytes that will later be extracted.
            }
        }
        val actual = digest.digest().joinToString("") { "%02x".format(it) }
        check(actual.equals(current.sha256, ignoreCase = true)) { "Rootfs SHA-256 verification failed" }
    }

    private fun validPayload(directory: File): Boolean =
        File(directory, "usr/bin/env").isFile &&
            File(directory, "usr/local/bin/node").isFile &&
            File(directory, "opt/agy-go/bridge/server.mjs").isFile &&
            File(directory, "opt/agy-go/runtime-supervisor.sh").isFile

    /** Publishes a complete tree only. The user's /root survives rootfs replacement. */
    private fun activate(version: String) {
        var previousRetired = false
        versionFile.delete()
        retired.deleteRecursively()
        if (rootfs.exists()) {
            if (homeCarry.exists()) homeCarry.deleteRecursively()
            val existingHome = File(rootfs, "root")
            if (existingHome.exists()) check(existingHome.renameTo(homeCarry)) { "Unable to preserve Linux home" }
            check(rootfs.renameTo(retired)) {
                if (homeCarry.exists()) homeCarry.renameTo(existingHome)
                "Unable to stage previous rootfs"
            }
            previousRetired = true
        }
        if (!staging.renameTo(rootfs)) {
            if (previousRetired) {
                retired.renameTo(rootfs)
                if (homeCarry.exists()) homeCarry.renameTo(File(rootfs, "root"))
            }
            throw IllegalStateException("Unable to activate extracted rootfs")
        }
        if (homeCarry.exists()) {
            File(rootfs, "root").deleteRecursively()
            check(homeCarry.renameTo(File(rootfs, "root"))) { "Unable to restore Linux home after upgrade" }
        }
        val temporaryVersion = File(runtimeDir, "rootfs.version.tmp")
        temporaryVersion.writeText(version)
        check(temporaryVersion.renameTo(versionFile)) { "Unable to commit runtime version" }
        retired.deleteRecursively()
    }

    private fun recoverInterruptedActivation(): Boolean {
        if (homeCarry.exists() && rootfs.isDirectory && !versionFile.exists() && validPayload(rootfs)) {
            File(rootfs, "root").deleteRecursively()
            check(homeCarry.renameTo(File(rootfs, "root"))) { "Unable to finish Linux home recovery" }
            versionFile.writeText(manifest.runtimeVersion)
            retired.deleteRecursively()
            return true
        }
        if (!rootfs.exists() && retired.isDirectory) {
            check(retired.renameTo(rootfs)) { "Unable to roll back interrupted rootfs activation" }
            if (homeCarry.exists()) homeCarry.renameTo(File(rootfs, "root"))
        }
        return false
    }
}
