package dev.agygo.runtime

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.util.concurrent.Executors

/** Process-wide runtime owner shared by Flutter and the foreground service. */
class AgyRuntimeController private constructor(context: Context) {
    enum class Phase(val wire: String) {
        NOT_INSTALLED("notInstalled"), INSTALLING("installing"), STOPPED("stopped"),
        STARTING("starting"), RUNNING("running"), STOPPING("stopping"), ERROR("error"),
    }

    fun interface Sink { fun emit(event: Map<String, Any?>) }
    fun interface Done { fun complete(error: Throwable?) }

    private val app = context.applicationContext
    private val worker = Executors.newSingleThreadExecutor { Thread(it, "agy-runtime") }
    private val main = Handler(Looper.getMainLooper())
    private val prefs = app.getSharedPreferences("agy_runtime_recovery", Context.MODE_PRIVATE)
    private val installer = AgyRuntimeInstaller(app)
    private val process = AgyProcess(app)
    private val sinks = LinkedHashSet<Sink>()
    private val restartTimes = ArrayDeque<Long>()

    @Volatile private var phase = initialPhase()
    @Volatile private var message = ""
    @Volatile private var progress = 0L
    @Volatile private var progressTotal = 0L
    @Volatile private var engineReady = false
    @Volatile private var pid: Long? = null

    private fun initialPhase(): Phase = try {
        if (installer.isInstalled()) Phase.STOPPED else Phase.NOT_INSTALLED
    } catch (error: Throwable) {
        Phase.NOT_INSTALLED
    }

    fun addSink(sink: Sink) = synchronized(sinks) { sinks += sink }
    fun removeSink(sink: Sink) = synchronized(sinks) { sinks -= sink }

    private fun emitStatus() {
        val event = mapOf("type" to "status", "status" to status())
        synchronized(sinks) { sinks.toList() }.forEach { it.emit(event) }
    }

    private fun log(line: String) {
        val clean = line.replace(Regex("Bearer\\s+\\S+", RegexOption.IGNORE_CASE), "Bearer [REDACTED]")
        val event = mapOf("type" to "log", "line" to clean.take(2000))
        synchronized(sinks) { sinks.toList() }.forEach { it.emit(event) }
    }

    fun status(): Map<String, Any?> = mapOf(
        "phase" to phase.wire,
        "bridgeUrl" to "http://127.0.0.1:4080",
        "remoteControlActive" to false,
        "message" to message,
        "progress" to progress,
        "progressTotal" to progressTotal,
        "installedVersion" to runCatching { installer.installedVersion() }.getOrNull(),
        "bundledVersion" to runCatching { installer.manifest.runtimeVersion }.getOrNull(),
        "abi" to runCatching { installer.manifest.abi }.getOrNull(),
        "engineReady" to engineReady,
        "authState" to "unknown",
        "pid" to pid,
    )

    fun install(done: Done) {
        worker.execute {
            if (process.isRunning()) return@execute complete(done, IllegalStateException("Stop the runtime before reinstalling"))
            phase = Phase.INSTALLING
            message = "Verifying bundled Ubuntu, Node.js and bridge"
            progress = 0
            progressTotal = runCatching { installer.manifest.bytes }.getOrDefault(0L)
            engineReady = false
            emitStatus()
            try {
                installer.install { read, total ->
                    progress = read
                    progressTotal = total
                    message = "Deploying runtime ${if (total > 0) "(${read * 100 / total}%)" else ""}"
                    emitStatus()
                }
                phase = Phase.STOPPED
                message = "Runtime installed; official agy deploys on first start"
                progress = progressTotal
                complete(done, null)
            } catch (error: Throwable) {
                phase = Phase.ERROR
                message = error.message ?: "Runtime installation failed"
                complete(done, error)
            }
            emitStatus()
        }
    }

    fun start(done: Done) {
        worker.execute {
            if (phase == Phase.RUNNING && process.isRunning() && engineReady) return@execute complete(done, null)
            restartTimes.clear()
            startLocked(done)
        }
    }

    private fun startLocked(done: Done?) {
        if (!installer.isInstalled()) {
            phase = Phase.NOT_INSTALLED
            message = "Install the bundled runtime first"
            emitStatus()
            complete(done, IllegalStateException(message))
            return
        }
        phase = Phase.STARTING
        message = "Starting persistent PRoot supervisor"
        engineReady = false
        emitStatus()
        try {
            pid = process.start(object : AgyProcess.Listener {
                override fun onLog(line: String) = log(line)
                override fun onExit(code: Int) = worker.execute { unexpectedExit(code) }
            })
            prefs.edit().putBoolean(KEY_RECOVERY, true).apply()
            if (awaitReady()) {
                phase = Phase.RUNNING
                engineReady = true
                message = "PRoot and official agy are ready"
                complete(done, null)
            } else {
                process.stop()
                pid = null
                phase = Phase.ERROR
                engineReady = false
                prefs.edit().putBoolean(KEY_RECOVERY, false).apply()
                if (message.startsWith("Starting persistent")) message = "Bridge or agy did not become ready"
                complete(done, IllegalStateException(message))
            }
        } catch (error: Throwable) {
            phase = Phase.ERROR
            engineReady = false
            message = error.message ?: "Runtime start failed"
            prefs.edit().putBoolean(KEY_RECOVERY, false).apply()
            complete(done, error)
        }
        emitStatus()
    }

    private fun awaitReady(): Boolean {
        val deadline = SystemClock.elapsedRealtime() + 5 * 60 * 1000
        while (SystemClock.elapsedRealtime() < deadline) {
            if (!process.isRunning()) return false
            val health = process.health()
            if (health != null) {
                val bootstrap = health.optJSONObject("bootstrap")
                val state = bootstrap?.optString("state").orEmpty()
                val detail = bootstrap?.optString("message").orEmpty()
                message = when (state) {
                    "installing" -> "Deploying official agy CLI…"
                    "error" -> "Official agy deployment failed: $detail"
                    else -> "Waiting for official agy readiness"
                }
                if (health.optBoolean("ready", false)) return true
                if (state == "error") return false
            }
            Thread.sleep(600)
        }
        message = "Timed out waiting for official agy readiness"
        return false
    }

    private fun unexpectedExit(code: Int) {
        pid = null
        engineReady = false
        val wasReady = phase == Phase.RUNNING || phase == Phase.STARTING
        if (!wasReady || !prefs.getBoolean(KEY_RECOVERY, false)) return
        val now = SystemClock.elapsedRealtime()
        while (restartTimes.isNotEmpty() && now - restartTimes.first() > 10 * 60 * 1000) restartTimes.removeFirst()
        if (restartTimes.size >= 3) {
            phase = Phase.ERROR
            message = "PRoot exited repeatedly; automatic restart suspended (last code $code)"
            prefs.edit().putBoolean(KEY_RECOVERY, false).apply()
            emitStatus()
            return
        }
        restartTimes.addLast(now)
        phase = Phase.STARTING
        message = "PRoot exited unexpectedly ($code); restarting ${restartTimes.size}/3"
        emitStatus()
        Thread.sleep((restartTimes.size * 1500).toLong())
        startLocked(null)
    }

    fun stop(done: Done) {
        worker.execute {
            phase = Phase.STOPPING
            message = "Stopping bridge and official agy children"
            prefs.edit().putBoolean(KEY_RECOVERY, false).apply()
            restartTimes.clear()
            emitStatus()
            try {
                process.stop()
                pid = null
                engineReady = false
                phase = if (installer.isInstalled()) Phase.STOPPED else Phase.NOT_INSTALLED
                message = "Runtime stopped"
                complete(done, null)
            } catch (error: Throwable) {
                phase = Phase.ERROR
                message = error.message ?: "Runtime stop failed"
                complete(done, error)
            }
            emitStatus()
        }
    }

    fun restart(done: Done) {
        worker.execute {
            phase = Phase.STOPPING
            emitStatus()
            process.stop()
            startLocked(done)
        }
    }

    fun shouldRecoverService(): Boolean =
        prefs.getBoolean(KEY_RECOVERY, false) && runCatching { installer.isInstalled() }.getOrDefault(false)

    private fun complete(done: Done?, error: Throwable?) {
        emitStatus()
        if (done != null) main.post { done.complete(error) }
    }

    companion object {
        private const val KEY_RECOVERY = "eligible"
        @Volatile private var instance: AgyRuntimeController? = null
        fun get(context: Context): AgyRuntimeController = instance ?: synchronized(this) {
            instance ?: AgyRuntimeController(context.applicationContext).also { instance = it }
        }
    }
}
