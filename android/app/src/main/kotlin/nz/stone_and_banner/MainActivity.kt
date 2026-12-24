package nz.stone_and_banner

import android.content.Intent
import android.os.Build
import java.net.Inet4Address
import java.net.NetworkInterface
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var checkUpdateOnFocus = false
    private var invitationChannel: MethodChannel? = null
    private val pendingInvitations = mutableListOf<String>()

    private fun receiveInvitation(intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        // Links shared before the move to sb.dickhq.nz still open the app.
        val website = (uri.host == "sb.dickhq.nz" && uri.path in listOf("/", "")) ||
            (uri.host == "brandonp2412.github.io" &&
                uri.path in listOf("/stone-and-banner/", "/stone-and-banner"))
        // A ?profile= link moves a player's profile here from a browser.
        val profile = uri.getQueryParameter("profile")
            ?.matches(Regex("^[a-f0-9]{32}$")) == true
        if (uri.scheme != "https" || !website ||
            (uri.fragment?.startsWith("p2p=") != true && !profile) ||
            uri.toString().length > 30000) return
        pendingInvitations.add(uri.toString())
        // Clear consumed data so an activity recreation cannot join twice.
        intent.data = null
        invitationChannel?.invokeMethod("available", null)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        receiveInvitation(intent)
    }


    override fun onStart() {
        super.onStart()
        checkUpdateOnFocus = true
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && checkUpdateOnFocus) {
            checkUpdateOnFocus = false
            UpdateJob.installOnOpen(this)
        }
    }

    override fun onPause() {
        UpdateJob.activityPaused(this)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        UpdateJob.schedule(this)
    }

    /** Asks for the fastest rate at this resolution, or lets the system choose. */
    @Suppress("DEPRECATION") // Activity.getDisplay needs API 30.
    private fun holdPeakRefreshRate(hold: Boolean) {
        val display = windowManager.defaultDisplay
        val current = display.mode
        val peak = display.supportedModes.filter {
            it.physicalWidth == current.physicalWidth &&
                it.physicalHeight == current.physicalHeight
        }.maxOf { it.refreshRate }
        window.attributes = window.attributes.apply {
            preferredRefreshRate = if (hold) peak else 0f
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        invitationChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "stone_and_banner/invitations"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "takePending") {
                    val links = pendingInvitations.toList()
                    pendingInvitations.clear()
                    result.success(links)
                } else result.notImplemented()
            }
        }
        receiveInvitation(intent)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "stone_and_banner/updates")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "status" -> result.success(UpdateJob.settings(this))
                        "updateNow" -> UpdateJob.updateNow(this) { result.success(it) }
                        "setEnabled" -> {
                            UpdateJob.setEnabled(this, call.arguments == true)
                            result.success(UpdateJob.settings(this))
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("APP_UPDATES", error.message, null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "stone_and_banner/display")
            .setMethodCallHandler { call, result ->
                if (call.method != "holdPeakRate") {
                    result.notImplemented()
                } else {
                    holdPeakRefreshRate(call.arguments == true)
                    result.success(null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "stone_and_banner/lan")
            .setMethodCallHandler { call, result ->
                if (call.method != "subnets") {
                    result.notImplemented()
                } else {
                    try {
                        val networks = NetworkInterface.getNetworkInterfaces().toList()
                            .filter { it.isUp && !it.isLoopback && !it.isPointToPoint }
                            .flatMap { iface ->
                                iface.interfaceAddresses.filter {
                                    it.address is Inet4Address && it.broadcast != null
                                }.map {
                                    mapOf("name" to iface.name,
                                        "address" to it.address.hostAddress,
                                        "prefix" to it.networkPrefixLength.toInt())
                                }
                            }
                        result.success(networks)
                    } catch (error: Exception) {
                        result.error("LAN_NETWORKS", error.message, null)
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "stone_and_banner/multiplayer")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "start" -> {
                            val intent = Intent(this, MultiplayerService::class.java)
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent)
                            else startService(intent)
                            result.success(null)
                        }
                        "stop" -> {
                            stopService(Intent(this, MultiplayerService::class.java))
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("MULTIPLAYER_SERVICE", error.message, null)
                }
            }
    }
}
