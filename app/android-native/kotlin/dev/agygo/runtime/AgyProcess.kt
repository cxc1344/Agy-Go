package dev.agygo.runtime

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/** Owns one persistent PRoot supervisor; the bridge owns official agy children. */
class AgyProcess(private val context: Context) {
    interface Listener {
        fun onLog(line: String)
        fun onExit(code: Int)
    }

    val runtimeDir = File(context.filesDir, "runtime")
    val rootfsDir = File(runtimeDir, "rootfs")
    private val nativeDir = File(context.applicationInfo.nativeLibraryDir)
    private val prootBin = File(nativeDir, "libproot.so")
    @Volatile private var process: Process? = null
    @Volatile private var stopping = false

    fun isRunning(): Boolean = process?.isAlive == true
    // Android's java.lang.Process has no pid() method. PID is display-only
    // (the UI already shows '—' for null), so report none instead of failing compile.
    fun pid(): Long? = null

    fun start(listener: Listener): Long? {
        if (isRunning()) return null
        require(File(rootfsDir, "usr/local/bin/node").isFile) { "Node.js is missing from the installed rootfs" }
        require(File(rootfsDir, "opt/agy-go/runtime-supervisor.sh").isFile) { "Runtime supervisor is missing" }
        require(prootBin.isFile) { "libproot.so is not packaged for this ABI" }
        require(File(nativeDir, "libtalloc.so").isFile) { "libtalloc.so is not packaged" }
        val tmp = File(runtimeDir, "tmp").apply { mkdirs() }
        val command = mutableListOf(
            prootBin.absolutePath,
            "--link2symlink",
            "-0",
            "-r", rootfsDir.absolutePath,
            "-b", "/dev",
            "-b", "/proc",
            "-b", "/sys",
            "-b", "${tmp.absolutePath}:/tmp",
            "-w", "/root",
            "/usr/bin/env", "-i",
            "HOME=/root",
            "PATH=/root/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
            "LANG=C.UTF-8",
            "AGY_BRIDGE_HOST=127.0.0.1",
            "AGY_BRIDGE_PORT=4080",
            "AGY_WORKSPACE=/root/workspace",
            "AGY_GO_DATA_DIR=/root/.agy-go",
            "/opt/agy-go/runtime-supervisor.sh",
        )
        stopping = false
        val launched = ProcessBuilder(command).apply {
            directory(runtimeDir)
            environment()["PROOT_TMP_DIR"] = tmp.absolutePath
            environment()["PROOT_LOADER"] = File(nativeDir, "libproot-loader.so").absolutePath
            environment()["LD_LIBRARY_PATH"] = nativeDir.absolutePath
            redirectErrorStream(true)
        }.start()
        process = launched
        Thread({ launched.inputStream.bufferedReader().forEachLine { listener.onLog(it) } }, "agy-proot-logs").start()
        Thread({
            val code = launched.waitFor()
            if (process === launched) process = null
            if (!stopping) listener.onExit(code)
        }, "agy-proot-exit").start()
        return null
    }

    /** Returns parsed health only when the HTTP envelope and agy readiness both pass. */
    fun health(): JSONObject? {
        if (!isRunning()) return null
        val connection = (URL("http://127.0.0.1:4080/agy-go/v1/health").openConnection() as HttpURLConnection).apply {
            connectTimeout = 900
            readTimeout = 900
            requestMethod = "GET"
        }
        return try {
            if (connection.responseCode != 200) return null
            val text = connection.inputStream.bufferedReader().use { it.readText() }
            JSONObject(text)
        } catch (_: Exception) {
            null
        } finally {
            connection.disconnect()
        }
    }

    fun stop() {
        stopping = true
        val current = process ?: return
        requestGracefulShutdown()
        try {
            if (!current.waitFor(2500, TimeUnit.MILLISECONDS)) {
                current.destroy()
                if (!current.waitFor(1500, TimeUnit.MILLISECONDS)) current.destroyForcibly()
            }
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
            current.destroyForcibly()
        } finally {
            if (process === current) process = null
        }
    }

    private fun requestGracefulShutdown() {
        val connection = try {
            URL("http://127.0.0.1:4080/agy-go/v1/shutdown").openConnection() as HttpURLConnection
        } catch (_: Exception) {
            return
        }
        try {
            connection.connectTimeout = 400
            connection.readTimeout = 700
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.outputStream.use { it.write(ByteArray(0)) }
            connection.responseCode
        } catch (_: Exception) {
            // The native supervisor is the fallback when HTTP is unavailable.
        } finally {
            connection.disconnect()
        }
    }
}
