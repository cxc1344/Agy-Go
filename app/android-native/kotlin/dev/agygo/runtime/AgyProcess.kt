package dev.agygo.runtime

import android.content.Context
import java.io.File

/**
 * Launches Ubuntu 24.04 arm64 rootfs via PRoot without root or Termux,
 * running `agy --remote-control` alongside `agy-go-bridge` on 127.0.0.1:4080.
 */
class AgyProcess(private val context: Context) {
    private var bridgeProcess: Process? = null
    private var agyRemoteProcess: Process? = null

    val runtimeDir: File get() = File(context.filesDir, "runtime")
    val rootfsDir: File get() = File(runtimeDir, "rootfs")
    val prootBin: File get() = File(context.applicationInfo.nativeLibraryDir, "libproot.so")

    fun isInstalled(): Boolean = File(rootfsDir, "usr/bin/env").exists()

    fun isRunning(): Boolean = bridgeProcess?.isAlive == true

    private fun buildProotCommand(innerCmd: List<String>): ProcessBuilder {
        val tmpDir = File(runtimeDir, "tmp").apply { mkdirs() }
        val cmd = mutableListOf(
            prootBin.absolutePath,
            "--link2symlink",
            "-0",
            "-r", rootfsDir.absolutePath,
            "-b", "/dev",
            "-b", "/proc",
            "-b", "/sys",
            "-b", "${tmpDir.absolutePath}:/tmp",
            "-w", "/root",
            "/usr/bin/env", "-i",
            "HOME=/root",
            "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
            "LANG=C.UTF-8",
            "AGY_BRIDGE_HOST=127.0.0.1",
            "AGY_BRIDGE_PORT=4080"
        )
        cmd.addAll(innerCmd)
        return ProcessBuilder(cmd).apply {
            environment()["PROOT_TMP_DIR"] = tmpDir.absolutePath
            redirectErrorStream(true)
        }
    }

    fun start(enableRemoteControl: Boolean = true, onLog: (String) -> Unit) {
        if (isRunning()) return
        require(isInstalled()) { "Ubuntu rootfs is not installed at ${rootfsDir.absolutePath}" }

        val bridge = buildProotCommand(listOf("node", "/opt/agy-go/bridge/server.mjs")).start()
        bridgeProcess = bridge
        Thread {
            bridge.inputStream.bufferedReader().forEachLine { onLog("[bridge] $it") }
        }.start()

        if (enableRemoteControl) {
            val remote = buildProotCommand(listOf("agy", "--remote-control")).start()
            agyRemoteProcess = remote
            Thread {
                remote.inputStream.bufferedReader().forEachLine { onLog("[agy] $it") }
            }.start()
        }
    }

    fun stop() {
        agyRemoteProcess?.destroy()
        bridgeProcess?.destroy()
        agyRemoteProcess = null
        bridgeProcess = null
    }
}
