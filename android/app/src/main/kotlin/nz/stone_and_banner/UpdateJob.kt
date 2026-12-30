package nz.stone_and_banner

import android.app.Activity
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.lang.ref.WeakReference
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class UpdateJob : JobService() {
    private val executor = Executors.newSingleThreadExecutor()
    @Volatile private var activeJob: JobParameters? = null

    override fun onStartJob(params: JobParameters): Boolean {
        if (!checking.compareAndSet(false, true)) return false
        activeJob = params
        executor.execute {
            var retry = false
            try {
                if (enabled(this) && packageManager.canRequestPackageInstalls()) {
                    retry = downloadUpdate(this, false) { activeJob === params } == "cancelled"
                }
            } catch (error: Exception) {
                Log.w(TAG, "Update check failed", error)
                retry = true
            } finally {
                checking.set(false)
                if (activeJob === params) {
                    activeJob = null
                    jobFinished(params, retry)
                }
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        activeJob = null
        return enabled(this)
    }

    override fun onDestroy() {
        executor.shutdown()
        super.onDestroy()
    }

    companion object {
        private fun downloadUpdate(context: Context, manual: Boolean, isActive: () -> Boolean): String {
            return with(context) {
                val current = packageManager.getPackageInfo(packageName, 0).longVersionCode
                val feed = URL(FEED)
                val release = fetch(feed) { stream ->
                    val contents = ByteArrayOutputStream()
                    val buffer = ByteArray(4096)
                    var count = stream.read(buffer)
                    while (count >= 0) {
                        require(contents.size() + count <= 65_536) { "Update metadata is too large" }
                        contents.write(buffer, 0, count)
                        count = stream.read(buffer)
                    }
                    JSONObject(contents.toString(Charsets.UTF_8.name()))
                }
                val assets = release.getJSONObject("apks")
                val installedAbi = when (applicationInfo.nativeLibraryDir.substringAfterLast('/')) {
                    "arm" -> "armeabi-v7a"
                    "arm64" -> "arm64-v8a"
                    else -> applicationInfo.nativeLibraryDir.substringAfterLast('/')
                }
                val asset = assets.optJSONObject(installedAbi)
                    ?: Build.SUPPORTED_ABIS.firstNotNullOfOrNull { assets.optJSONObject(it) }
                    ?: error("No compatible update APK")
                val version = asset.getLong("versionCode")
                if (version <= current) return@with "current"
                if (hasPreparedUpdate(this, version)) {
                    if (manual) preferences(this).edit().putBoolean(MANUAL, true).apply()
                    return@with "ready"
                }
                val apk = feed.toURI().resolve(asset.getString("file")).toURL()
                require(apk.protocol == feed.protocol && apk.authority == feed.authority &&
                    apk.path.substringBeforeLast('/') == feed.path.substringBeforeLast('/') &&
                    apk.path.endsWith(".apk")) { "Invalid update URL" }

                val installer = packageManager.packageInstaller
                val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
                params.setAppPackageName(packageName)
                params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
                val sessionId = installer.createSession(params)
                var prepared = false
                try {
                    installer.openSession(sessionId).use { session ->
                        val digest = MessageDigest.getInstance("SHA-256")
                        val size = asset.getLong("size")
                        require(size in 1..500_000_000L) { "Invalid update size" }
                        fetch(apk) { input ->
                            session.openWrite("base.apk", 0, size).use { output ->
                                val buffer = ByteArray(64 * 1024)
                                var total = 0L
                                while (true) {
                                    if (!isActive()) return@fetch
                                    val read = input.read(buffer)
                                    if (read < 0) break
                                    total += read
                                    require(total <= size) { "Update exceeds the declared size" }
                                    digest.update(buffer, 0, read)
                                    output.write(buffer, 0, read)
                                }
                                require(total == size) { "Incomplete update download" }
                                session.fsync(output)
                            }
                        }
                        if (!isActive()) return@with "cancelled"
                        val actual = digest.digest().joinToString("") { "%02x".format(it.toInt() and 255) }
                        require(actual == asset.getString("sha256")) { "Update digest mismatch" }
                        if (!isActive()) return@with "cancelled"
                        prepared = savePreparedUpdate(this, sessionId, version, manual)
                        if (prepared) Log.i(TAG, "Downloaded update $version. Waiting for app launch.")
                    }
                } finally {
                    if (!prepared) installer.abandonSession(sessionId)
                }
                return@with if (prepared) "ready" else "cancelled"
            }
        }

        private fun <T> fetch(url: URL, read: (java.io.InputStream) -> T): T {
            val connection = (url.openConnection() as HttpURLConnection).apply {
                connectTimeout = 15_000
                readTimeout = 30_000
            }
            try {
                check(connection.responseCode == 200) { "Update server returned ${connection.responseCode}" }
                return connection.inputStream.use(read)
            } finally {
                connection.disconnect()
            }
        }

        internal const val TAG = "StoneBannerUpdate"
        private const val FEED = "https://github.com/brandonp2412/stone-and-banner/releases/latest/download/android-update.json"
        private val checking = AtomicBoolean()
        private const val PERIODIC_JOB = 731
        private const val FIRST_CHECK = 732
        private const val SESSION_ID = "preparedSession"
        private const val SESSION_VERSION = "preparedVersion"
        private const val MANUAL = "manualInstall"
        private var openingActivity = WeakReference<Activity>(null)
        private var pendingConfirmation: Intent? = null
        @Volatile var multiplayerActive = false

        private fun preferences(context: Context) = context.getSharedPreferences("app_updates", Context.MODE_PRIVATE)
        private fun supported(context: Context) = !BuildConfig.PLAY_STORE &&
            Build.VERSION.SDK_INT >= 31 &&
            context.packageManager.getInstallSourceInfo(context.packageName).installingPackageName != "com.android.vending"

        private fun enabled(context: Context) = supported(context) &&
            preferences(context).getBoolean("enabled", false)

        fun settings(context: Context): Map<String, Boolean> = mapOf(
            "supported" to supported(context),
            "enabled" to enabled(context),
            "permitted" to (supported(context) && context.packageManager.canRequestPackageInstalls()),
            "needsConfirmation" to preferences(context).getBoolean("needsConfirmation", false)
        )

        @Synchronized
        fun setEnabled(context: Context, enabled: Boolean) {
            if (!supported(context)) return
            preferences(context).edit().putBoolean("enabled", enabled)
                .remove("needsConfirmation").apply()
            if (!enabled) discardUncommittedUpdate(context)
            if (enabled && !context.packageManager.canRequestPackageInstalls()) {
                context.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${context.packageName}")))
            }
            schedule(context)
        }

        fun schedule(context: Context) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (!enabled(context)) {
                scheduler.cancel(PERIODIC_JOB)
                scheduler.cancel(FIRST_CHECK)
                return
            }
            if (!context.packageManager.canRequestPackageInstalls() ||
                scheduler.getPendingJob(PERIODIC_JOB) != null) return
            val service = ComponentName(context, UpdateJob::class.java)
            val periodic = JobInfo.Builder(PERIODIC_JOB, service)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPeriodic(60 * 60 * 1000L)
                .setPersisted(true)
                .build()
            val first = JobInfo.Builder(FIRST_CHECK, service)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setMinimumLatency(10_000L)
                .setBackoffCriteria(30_000L, JobInfo.BACKOFF_POLICY_LINEAR)
                .build()
            scheduler.schedule(periodic)
            scheduler.schedule(first)
        }

        private fun discardUncommittedUpdate(context: Context) {
            val prefs = preferences(context)
            val id = prefs.getInt(SESSION_ID, -1)
            val installer = context.packageManager.packageInstaller
            val session = installer.getSessionInfo(id)
            if (session?.isSealed == true) return
            prefs.edit().remove(SESSION_ID).remove(SESSION_VERSION).remove(MANUAL).apply()
            if (session != null) installer.abandonSession(id)
        }

        @Synchronized
        private fun hasPreparedUpdate(context: Context, version: Long): Boolean {
            val prefs = preferences(context)
            val id = prefs.getInt(SESSION_ID, -1)
            val session = context.packageManager.packageInstaller.getSessionInfo(id) ?: return false
            return session.isSealed || prefs.getLong(SESSION_VERSION, 0) >= version
        }

        @Synchronized
        private fun savePreparedUpdate(context: Context, sessionId: Int, version: Long, manual: Boolean): Boolean {
            if ((!manual && !enabled(context)) || !context.packageManager.canRequestPackageInstalls() ||
                hasPreparedUpdate(context, version)) return false
            val prefs = preferences(context)
            val previous = prefs.getInt(SESSION_ID, -1)
            if (!prefs.edit().putInt(SESSION_ID, sessionId).putLong(SESSION_VERSION, version).putBoolean(MANUAL, manual).commit()) {
                return false
            }
            val installer = context.packageManager.packageInstaller
            if (installer.getSessionInfo(previous) != null) installer.abandonSession(previous)
            return true
        }

        private fun installRequested(context: Context) =
            enabled(context) || preferences(context).getBoolean(MANUAL, false)

        fun updateNow(activity: Activity, complete: (String) -> Unit) {
            if (!supported(activity)) { complete("unsupported"); return }
            if (multiplayerActive) { complete("multiplayer"); return }
            if (!activity.packageManager.canRequestPackageInstalls()) {
                activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${activity.packageName}")))
                complete("permission")
                return
            }
            if (!checking.compareAndSet(false, true)) { complete("busy"); return }
            val context = activity.applicationContext
            Thread {
                val outcome = try {
                    downloadUpdate(context, true) { true }
                } catch (error: Exception) {
                    Log.w(TAG, "Manual update failed", error)
                    "failed"
                } finally {
                    checking.set(false)
                }
                activity.runOnUiThread {
                    if (outcome == "ready" && !activity.isDestroyed && !activity.isFinishing) {
                        installOnOpen(activity)
                    }
                    complete(outcome)
                }
            }.start()
        }

        /** Called by the activity the first time its window gains focus after opening. */
        @Synchronized
        fun installOnOpen(activity: Activity) {
            openingActivity = WeakReference(activity)
            if (!activity.hasWindowFocus() || !installRequested(activity) || multiplayerActive ||
                !activity.packageManager.canRequestPackageInstalls()) return

            val prefs = preferences(activity)
            val sessionId = prefs.getInt(SESSION_ID, -1)
            val installer = activity.packageManager.packageInstaller
            val info = installer.getSessionInfo(sessionId) ?: return
            if (info.isSealed) {
                showPendingConfirmation()
                return
            }
            try {
                val version = prefs.getLong(SESSION_VERSION, 0)
                val current = activity.packageManager.getPackageInfo(activity.packageName, 0).longVersionCode
                if (version <= current) {
                    discardUncommittedUpdate(activity)
                    return
                }
                installer.openSession(sessionId).use { session ->
                    val callback = Intent(activity, UpdateResult::class.java).putExtra("session", sessionId)
                    val sender = PendingIntent.getBroadcast(activity, sessionId, callback, PendingIntent.FLAG_MUTABLE)
                    Log.i(TAG, "Submitting update $version as the game opens")
                    session.commit(sender.intentSender)
                }
            } catch (error: Exception) {
                Log.w(TAG, "Could not start update install", error)
            }
        }

        @Synchronized
        fun activityPaused(activity: Activity) {
            if (openingActivity.get() === activity) openingActivity.clear()
        }

        private fun showPendingConfirmation() {
            val activity = openingActivity.get() ?: return
            val confirmation = pendingConfirmation ?: return
            if (!activity.hasWindowFocus() || !installRequested(activity)) return
            try {
                activity.startActivity(confirmation)
                pendingConfirmation = null
            } catch (error: Exception) {
                Log.w(TAG, "Could not open update confirmation", error)
            }
        }

        @Synchronized
        fun recordResult(context: Context, intent: Intent, status: Int) {
            val prefs = preferences(context)
            if (intent.getIntExtra("session", -1) != prefs.getInt(SESSION_ID, -1)) return
            if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                @Suppress("DEPRECATION")
                pendingConfirmation = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                showPendingConfirmation()
                return
            }
            pendingConfirmation = null
            prefs.edit().remove(SESSION_ID).remove(SESSION_VERSION).remove(MANUAL)
                .putBoolean("needsConfirmation", status == PackageInstaller.STATUS_FAILURE_BLOCKED)
                .apply()
        }
    }
}

class UpdateResult : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        Log.i(UpdateJob.TAG, "Installer result $status: ${intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}")
        UpdateJob.recordResult(context, intent, status)
    }
}
