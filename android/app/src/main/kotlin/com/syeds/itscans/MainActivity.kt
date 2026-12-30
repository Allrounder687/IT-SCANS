package com.syeds.itscans

import android.app.Activity
import android.app.ActivityManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.MediaStore
import android.util.Log
import androidx.core.app.ActivityCompat.startIntentSenderForResult
import com.google.android.gms.common.GoogleApiAvailabilityLight
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.moduleinstall.InstallStatusListener
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.android.gms.common.moduleinstall.ModuleInstallStatusUpdate
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.documentscanner.GmsDocumentScanner
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val TAG = "ITSCANS_SCANNER"
        private const val CHANNEL = "com.syeds.itscans/platform"
        private const val PREFS_NAME = "itscans_native_recovery"
        private const val KEY_SCAN_IN_PROGRESS = "scan_in_progress"
        private const val KEY_ACTIVE_SCAN_MODE = "active_scan_mode"
        private const val KEY_RECOVERED_SCANS = "recovered_scans"
        private const val KEY_VERIFIED_MODES = "verified_scanner_modes"
        private const val KEY_VERIFIED_GMS_VERSION = "verified_gms_version"

        // Request codes used by flutter_doc_scanner for ML Kit Document Scanner
        private const val REQUEST_CODE_SCAN = 213312
        private const val REQUEST_CODE_SCAN_PDF = 216612

        // Dedicated request code for IT-SCANS native ML Kit launcher
        private const val REQUEST_CODE_NATIVE_SCAN_PDF = 217712

        private const val MODULE_CHECK_TIMEOUT_MS = 8_000L
        private const val MODULE_INSTALL_TIMEOUT_MS = 12_000L
    }

    private var wasRecreated = false
    private var activeScanHandledByDart = false
    private var pendingScanResult: MethodChannel.Result? = null
    private var pendingScanMode: String = "baseWithFilter"
    private val mainHandler = Handler(Looper.getMainLooper())
    private val scannerClientCache = mutableMapOf<String, GmsDocumentScanner>()
    private var verifiedModesCache: MutableSet<String>? = null
    private var activeModuleInstallClient: com.google.android.gms.common.moduleinstall.ModuleInstallClient? = null
    private var activeInstallListener: InstallStatusListener? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        wasRecreated = savedInstanceState != null
        super.onCreate(savedInstanceState)
    }

    override fun onDestroy() {
        mainHandler.removeCallbacksAndMessages(null)
        activeInstallListener?.let { listener ->
            try {
                activeModuleInstallClient?.unregisterListener(listener)
            } catch (_: Exception) {
                // Best-effort cleanup
            }
        }
        activeInstallListener = null
        activeModuleInstallClient = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "markScanStarted" -> {
                    activeScanHandledByDart = true
                    getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit()
                        .putBoolean(KEY_SCAN_IN_PROGRESS, true)
                        .apply()
                    result.success(null)
                }
                "markScanFinished" -> {
                    activeScanHandledByDart = false
                    getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        .edit()
                        .putBoolean(KEY_SCAN_IN_PROGRESS, false)
                        .apply()
                    result.success(null)
                }
                "getScannerDiagnostics" -> {
                    result.success(collectDiagnostics(call.argument<String>("scannerMode") ?: pendingScanMode))
                }
                "prewarmScanner" -> {
                    val modeKey = call.argument<String>("scannerMode") ?: "baseWithFilter"
                    val maxPages = (call.argument<Int>("maxPages") ?: 100).coerceAtLeast(1)
                    prewarmScannerClient(modeKey, maxPages)
                    result.success(null)
                }
                "startDocumentScan" -> {
                    val maxPages = (call.argument<Int>("maxPages") ?: 100).coerceAtLeast(1)
                    val modeKey = call.argument<String>("scannerMode") ?: "baseWithFilter"
                    startNativeDocumentScan(result, maxPages, modeKey)
                }
                "consumeRecoveredScans" -> {
                    val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    val raw = prefs.getString(KEY_RECOVERED_SCANS, "[]") ?: "[]"
                    prefs.edit().putString(KEY_RECOVERED_SCANS, "[]").apply()
                    result.success(raw)
                }
                "copyUriToFile" -> {
                    val uriString = call.argument<String>("uri")
                    val destPath = call.argument<String>("destPath")
                    if (uriString.isNullOrEmpty() || destPath.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "uri and destPath are required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        copyUriToPath(Uri.parse(uriString), File(destPath))
                        result.success(destPath)
                    } catch (e: Exception) {
                        Log.e(TAG, "copyUriToFile failed uri=$uriString dest=$destPath", e)
                        result.error("COPY_FAILED", e.message, buildErrorDetails("copyUriToFile", pendingScanMode, e))
                    }
                }
                "saveToDownloads" -> {
                    val sourcePath = call.argument<String>("sourcePath")
                    val fileName = call.argument<String>("fileName")
                    val mimeType = call.argument<String>("mimeType") ?: "application/pdf"
                    if (sourcePath.isNullOrEmpty() || fileName.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "sourcePath and fileName are required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val savedLocation = saveFileToDownloads(File(sourcePath), fileName, mimeType)
                        result.success(savedLocation)
                    } catch (e: Exception) {
                        Log.e(TAG, "saveToDownloads failed src=$sourcePath name=$fileName", e)
                        result.error("SAVE_FAILED", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getOrCreateScannerClient(modeKey: String, maxPages: Int): GmsDocumentScanner {
        val cacheKey = "$modeKey|$maxPages"
        scannerClientCache[cacheKey]?.let { return it }

        val scannerMode = when (modeKey) {
            "base" -> GmsDocumentScannerOptions.SCANNER_MODE_BASE
            "baseWithFilter" -> GmsDocumentScannerOptions.SCANNER_MODE_BASE_WITH_FILTER
            else -> GmsDocumentScannerOptions.SCANNER_MODE_FULL
        }

        val options = GmsDocumentScannerOptions.Builder()
            .setGalleryImportAllowed(true)
            .setPageLimit(maxPages)
            .setScannerMode(scannerMode)
            .setResultFormats(
                GmsDocumentScannerOptions.RESULT_FORMAT_PDF,
                GmsDocumentScannerOptions.RESULT_FORMAT_JPEG,
            )
            .build()

        return GmsDocumentScanning.getClient(options).also {
            scannerClientCache[cacheKey] = it
        }
    }

    private fun getVerifiedModes(): MutableSet<String> {
        verifiedModesCache?.let { return it }
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val currentGms = try {
            GoogleApiAvailabilityLight.getInstance().getApkVersion(applicationContext)
        } catch (_: Exception) {
            -1
        }
        val savedGms = prefs.getInt(KEY_VERIFIED_GMS_VERSION, -2)
        val set = if (savedGms == currentGms && currentGms > 0) {
            (prefs.getStringSet(KEY_VERIFIED_MODES, emptySet()) ?: emptySet()).toMutableSet()
        } else {
            mutableSetOf()
        }
        verifiedModesCache = set
        return set
    }

    private fun markModeVerified(modeKey: String) {
        val set = getVerifiedModes()
        if (!set.add(modeKey)) return
        val currentGms = try {
            GoogleApiAvailabilityLight.getInstance().getApkVersion(applicationContext)
        } catch (_: Exception) {
            -1
        }
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putInt(KEY_VERIFIED_GMS_VERSION, currentGms)
            .putStringSet(KEY_VERIFIED_MODES, HashSet(set))
            .apply()
    }

    private fun unmarkModeVerified(modeKey: String) {
        val set = getVerifiedModes()
        if (!set.remove(modeKey)) return
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putStringSet(KEY_VERIFIED_MODES, HashSet(set))
            .apply()
    }

    private fun prewarmScannerClient(modeKey: String, maxPages: Int) {
        val scanner = try {
            getOrCreateScannerClient(modeKey, maxPages)
        } catch (_: Exception) {
            return
        }
        if (getVerifiedModes().contains(modeKey)) return
        try {
            ModuleInstall.getClient(this).areModulesAvailable(scanner)
                .addOnSuccessListener { response ->
                    if (response.areModulesAvailable()) {
                        markModeVerified(modeKey)
                        Log.i(TAG, "Prewarmed ML Kit scanner mode=$modeKey")
                    }
                }
        } catch (_: Exception) {
            // Best-effort prewarm only.
        }
    }

    private fun startNativeDocumentScan(result: MethodChannel.Result, maxPages: Int, modeKey: String) {
        if (pendingScanResult != null) {
            result.error(
                "SCAN_IN_PROGRESS",
                "Another scan is already running.",
                collectDiagnostics(modeKey),
            )
            return
        }

        val scanner = try {
            getOrCreateScannerClient(modeKey, maxPages)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to create GmsDocumentScanner client mode=$modeKey diag=${collectDiagnostics(modeKey)}", e)
            result.error(
                "SCAN_CLIENT_INIT_FAILED",
                e.message ?: "Failed to initialize document scanner",
                buildErrorDetails("initClient", modeKey, e),
            )
            return
        }

        pendingScanResult = result
        pendingScanMode = modeKey
        activeScanHandledByDart = true
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_SCAN_IN_PROGRESS, true)
            .putString(KEY_ACTIVE_SCAN_MODE, modeKey)
            .apply()

        // Fast path: skip ModuleInstall IPC check and heavyweight diagnostics when
        // this mode was already verified for the installed GMS version.
        if (getVerifiedModes().contains(modeKey)) {
            Log.i(TAG, "Fast-launching cached ML Kit scan mode=$modeKey maxPages=$maxPages")
            launchScannerIntent(scanner, modeKey)
            return
        }

        Log.i(TAG, "Starting ML Kit scan (first check) mode=$modeKey maxPages=$maxPages")
        ensureModuleReadyThenLaunch(scanner, modeKey)
    }

    private fun ensureModuleReadyThenLaunch(scanner: GmsDocumentScanner, modeKey: String) {
        val settled = AtomicBoolean(false)
        val timeoutRunnable = Runnable {
            if (settled.compareAndSet(false, true)) {
                Log.w(TAG, "ModuleInstall availability check timed out mode=$modeKey; proceeding to launch")
                launchScannerIntent(scanner, modeKey)
            }
        }
        mainHandler.postDelayed(timeoutRunnable, MODULE_CHECK_TIMEOUT_MS)

        try {
            val moduleInstallClient = ModuleInstall.getClient(this)
            moduleInstallClient.areModulesAvailable(scanner)
                .addOnSuccessListener { response ->
                    mainHandler.removeCallbacks(timeoutRunnable)
                    if (!settled.compareAndSet(false, true)) return@addOnSuccessListener

                    if (response.areModulesAvailable()) {
                        markModeVerified(modeKey)
                        Log.i(TAG, "ML Kit modules available for mode=$modeKey")
                        launchScannerIntent(scanner, modeKey)
                    } else {
                        Log.w(TAG, "ML Kit modules missing for mode=$modeKey; requesting install")
                        installModuleThenLaunch(moduleInstallClient, scanner, modeKey)
                    }
                }
                .addOnFailureListener { e ->
                    mainHandler.removeCallbacks(timeoutRunnable)
                    if (!settled.compareAndSet(false, true)) return@addOnFailureListener
                    Log.w(TAG, "ModuleInstall check failed mode=$modeKey; attempting direct launch: ${e.message}", e)
                    launchScannerIntent(scanner, modeKey)
                }
        } catch (e: Exception) {
            mainHandler.removeCallbacks(timeoutRunnable)
            if (settled.compareAndSet(false, true)) {
                Log.w(TAG, "ModuleInstall unavailable mode=$modeKey; attempting direct launch: ${e.message}", e)
                launchScannerIntent(scanner, modeKey)
            }
        }
    }

    private fun installModuleThenLaunch(
        moduleInstallClient: com.google.android.gms.common.moduleinstall.ModuleInstallClient,
        scanner: GmsDocumentScanner,
        modeKey: String,
    ) {
        val settled = AtomicBoolean(false)
        var listenerRef: InstallStatusListener? = null

        val timeoutRunnable = Runnable {
            if (settled.compareAndSet(false, true)) {
                listenerRef?.let { moduleInstallClient.unregisterListener(it) }
                Log.w(TAG, "Module install timed out mode=$modeKey; falling back")
                finishPendingScanWithError(
                    "MODULE_UNAVAILABLE",
                    "Document scanner module download timed out for mode=$modeKey",
                    buildErrorDetails("moduleInstallTimeout", modeKey, null),
                )
            }
        }

        val listener = InstallStatusListener { update ->
            val state = update.installState
            Log.i(TAG, "Module install update mode=$modeKey state=$state errorCode=${update.errorCode}")
            when (state) {
                ModuleInstallStatusUpdate.InstallState.STATE_COMPLETED -> {
                    mainHandler.removeCallbacks(timeoutRunnable)
                    if (settled.compareAndSet(false, true)) {
                        listenerRef?.let { moduleInstallClient.unregisterListener(it) }
                        launchScannerIntent(scanner, modeKey)
                    }
                }
                ModuleInstallStatusUpdate.InstallState.STATE_FAILED,
                ModuleInstallStatusUpdate.InstallState.STATE_CANCELED -> {
                    mainHandler.removeCallbacks(timeoutRunnable)
                    if (settled.compareAndSet(false, true)) {
                        listenerRef?.let { moduleInstallClient.unregisterListener(it) }
                        finishPendingScanWithError(
                            "MODULE_UNAVAILABLE",
                            "Document scanner module install ended with state=$state errorCode=${update.errorCode}",
                            buildErrorDetails("moduleInstallState_$state", modeKey, null).apply {
                                put("moduleErrorCode", update.errorCode)
                            },
                        )
                    }
                }
            }
        }
        listenerRef = listener
        activeModuleInstallClient = moduleInstallClient
        activeInstallListener = listener

        mainHandler.postDelayed(timeoutRunnable, MODULE_INSTALL_TIMEOUT_MS)

        val request = ModuleInstallRequest.newBuilder()
            .addApi(scanner)
            .setListener(listener)
            .build()

        moduleInstallClient.installModules(request)
            .addOnSuccessListener { response ->
                if (response.areModulesAlreadyInstalled()) {
                    mainHandler.removeCallbacks(timeoutRunnable)
                    if (settled.compareAndSet(false, true)) {
                        moduleInstallClient.unregisterListener(listener)
                        launchScannerIntent(scanner, modeKey)
                    }
                }
            }
            .addOnFailureListener { e ->
                mainHandler.removeCallbacks(timeoutRunnable)
                if (settled.compareAndSet(false, true)) {
                    moduleInstallClient.unregisterListener(listener)
                    Log.e(TAG, "Module install request failed mode=$modeKey", e)
                    finishPendingScanWithError(
                        "MODULE_UNAVAILABLE",
                        e.message ?: "Failed to install document scanner module",
                        buildErrorDetails("moduleInstallFailed", modeKey, e),
                    )
                }
            }
    }

    private fun launchScannerIntent(scanner: GmsDocumentScanner, modeKey: String) {
        if (isFinishing || isDestroyed) {
            finishPendingScanWithError(
                "NO_ACTIVITY",
                "Activity is finishing before scanner launch",
                collectDiagnostics(modeKey),
            )
            return
        }

        scanner.getStartScanIntent(this)
            .addOnSuccessListener { intentSender: IntentSender ->
                try {
                    startIntentSenderForResult(
                        this,
                        intentSender,
                        REQUEST_CODE_NATIVE_SCAN_PDF,
                        null,
                        0,
                        0,
                        0,
                        null,
                    )
                } catch (e: Exception) {
                    Log.e(TAG, "Unable to launch document scanner intent mode=$modeKey", e)
                    finishPendingScanWithError(
                        "SCAN_LAUNCH_FAILED",
                        e.message ?: "Unable to launch document scanner",
                        buildErrorDetails("launchIntent", modeKey, e),
                    )
                }
            }
            .addOnFailureListener { e ->
                unmarkModeVerified(modeKey)
                Log.e(TAG, "getStartScanIntent failed mode=$modeKey diag=${collectDiagnostics(modeKey)}", e)
                finishPendingScanWithError(
                    "SCAN_START_FAILED",
                    e.message ?: "Unable to start document scanner",
                    buildErrorDetails("getStartScanIntent", modeKey, e),
                )
            }
    }

    private fun finishPendingScanWithSuccess(payload: Any?) {
        clearScanInProgressFlag()
        activeScanHandledByDart = false
        val pending = pendingScanResult
        pendingScanResult = null
        pending?.success(payload)
    }

    private fun finishPendingScanWithError(
        code: String,
        message: String,
        details: Map<String, Any?>,
    ) {
        clearScanInProgressFlag()
        activeScanHandledByDart = false
        val pending = pendingScanResult
        pendingScanResult = null
        pending?.error(code, message, details)
    }

    private fun clearScanInProgressFlag() {
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_SCAN_IN_PROGRESS, false)
            .apply()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val scanPendingFromPreviousProcess = prefs.getBoolean(KEY_SCAN_IN_PROGRESS, false)
        val storedMode = prefs.getString(KEY_ACTIVE_SCAN_MODE, pendingScanMode) ?: "full"

        if (requestCode == REQUEST_CODE_NATIVE_SCAN_PDF) {
            if (pendingScanResult != null) {
                handleNativeScanResult(resultCode, data, pendingScanMode)
                super.onActivityResult(requestCode, resultCode, data)
                return
            }
            if ((wasRecreated || !activeScanHandledByDart) && scanPendingFromPreviousProcess) {
                clearScanInProgressFlag()
                if (resultCode == Activity.RESULT_OK && data != null) {
                    recoverMlKitResult(data, storedMode)
                } else {
                    Log.w(TAG, "Recreated native scan ended resultCode=$resultCode mode=$storedMode")
                }
            }
            super.onActivityResult(requestCode, resultCode, data)
            return
        }

        val isMlKitScanCode = requestCode == REQUEST_CODE_SCAN || requestCode == REQUEST_CODE_SCAN_PDF

        // If Android killed or recreated the Activity while ML Kit was open,
        // FlutterDocScannerPlugin lost its pendingResult and will drop the result.
        // Recover the PDF (or fallback page image) directly into app storage so the scan is never lost.
        if (isMlKitScanCode && (wasRecreated || !activeScanHandledByDart) && scanPendingFromPreviousProcess) {
            clearScanInProgressFlag()
            if (resultCode == Activity.RESULT_OK && data != null) {
                recoverMlKitResult(data, storedMode)
            }
        }

        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun handleNativeScanResult(resultCode: Int, data: Intent?, modeKey: String) {
        when (resultCode) {
            Activity.RESULT_OK -> {
                try {
                    val scanResult = data?.let { GmsDocumentScanningResult.fromActivityResultIntent(it) }
                    if (scanResult == null) {
                        val extraKeys = data?.extras?.keySet()?.joinToString(",") ?: "none"
                        Log.e(TAG, "RESULT_OK with null GmsDocumentScanningResult mode=$modeKey extras=$extraKeys")
                        finishPendingScanWithError(
                            "SCAN_RESULT_EMPTY",
                            "Scanner returned no document result",
                            buildErrorDetails("nullScanResult", modeKey, null).apply {
                                put("extraKeys", extraKeys)
                            },
                        )
                        return
                    }

                    val pdf = scanResult.pdf
                    if (pdf != null && pdf.uri.toString().isNotEmpty()) {
                        Log.i(TAG, "Scan succeeded mode=$modeKey pages=${pdf.pageCount} uri=${pdf.uri}")
                        finishPendingScanWithSuccess(
                            mapOf(
                                "pdfUri" to pdf.uri.toString(),
                                "pageCount" to pdf.pageCount.coerceAtLeast(1),
                                "scannerMode" to modeKey,
                                "fellBackFromPdf" to false,
                            ),
                        )
                        return
                    }

                    // Fallback: if PDF generation failed or was omitted, preserve returned page image(s).
                    val pages = scanResult.pages.orEmpty()
                    if (pages.isNotEmpty()) {
                        val allImageUris = pages.map { page ->
                            val pageUri: Uri? = page.imageUri
                            requireNotNull(pageUri?.toString()?.takeIf { it.isNotBlank() }) {
                                "Scanner returned an empty page URI"
                            }
                        }
                        Log.w(TAG, "PDF result missing; falling back to ${allImageUris.size} page image(s) mode=$modeKey")
                        finishPendingScanWithSuccess(
                            mapOf(
                                "pdfUri" to "",
                                "imageUris" to allImageUris,
                                "pageCount" to allImageUris.size.coerceAtLeast(1),
                                "scannerMode" to modeKey,
                                "fellBackFromPdf" to true,
                            ),
                        )
                        return
                    }

                    Log.e(TAG, "RESULT_OK with neither PDF nor page images mode=$modeKey")
                    finishPendingScanWithError(
                        "SCAN_RESULT_EMPTY",
                        "Scanner returned neither PDF nor page images",
                        buildErrorDetails("emptyPdfAndPages", modeKey, null),
                    )
                } catch (e: Exception) {
                    Log.e(TAG, "Exception parsing scan result mode=$modeKey", e)
                    finishPendingScanWithError(
                        "SCAN_RESULT_PARSE_FAILED",
                        e.message ?: "Failed to parse scan result",
                        buildErrorDetails("parseResult", modeKey, e),
                    )
                }
            }

            Activity.RESULT_CANCELED -> {
                Log.i(TAG, "Scan canceled or dismissed by user/GMS UI mode=$modeKey")
                finishPendingScanWithSuccess(null)
            }

            else -> {
                val extraKeys = data?.extras?.keySet()?.joinToString(",") ?: "none"
                Log.e(TAG, "Scan failed with unexpected resultCode=$resultCode mode=$modeKey extras=$extraKeys")
                finishPendingScanWithError(
                    "SCAN_FAILED",
                    "Document scanner exited with resultCode=$resultCode",
                    buildErrorDetails("resultCode_$resultCode", modeKey, null).apply {
                        put("resultCode", resultCode)
                        put("extraKeys", extraKeys)
                    },
                )
            }
        }
    }

    private fun recoverMlKitResult(data: Intent, modeKey: String) {
        try {
            val scanResult = GmsDocumentScanningResult.fromActivityResultIntent(data) ?: run {
                Log.w(TAG, "recoverMlKitResult: null GmsDocumentScanningResult mode=$modeKey")
                return
            }
            val pdf = scanResult.pdf?.takeIf { it.uri.toString().isNotEmpty() }
            val imageUris = if (pdf == null) {
                scanResult.pages.orEmpty().map { page ->
                    val pageUri: Uri? = page.imageUri
                    requireNotNull(pageUri?.takeIf { it.toString().isNotBlank() }) {
                        "Recovered scan contains an empty page URI"
                    }
                }
            } else {
                emptyList()
            }
            val saved = RecoveredScanStore(
                scansDir = File(filesDir, "scans"),
                prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE),
                queueKey = KEY_RECOVERED_SCANS,
                openUri = { uri ->
                    if (uri.scheme == "file" && uri.path != null) {
                        FileInputStream(File(uri.path!!))
                    } else {
                        contentResolver.openInputStream(uri)
                            ?: throw IllegalStateException("Unable to open recovered scan URI")
                    }
                },
            ).persist(pdf?.uri, pdf?.pageCount ?: 0, imageUris)
            Log.i(TAG, "Recovered scan after Activity recreation path=${saved.file.absolutePath} pages=${saved.pageCount}")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to recover ML Kit scan result mode=$modeKey", e)
        } catch (e: OutOfMemoryError) {
            // A very large scan may exceed native PDF/bitmap memory. Do not publish a
            // partial document as a successful recovery; the store cleans temporary files.
            Log.e(TAG, "Insufficient memory to recover all scan pages mode=$modeKey", e)
        }
    }

    private fun collectDiagnostics(modeKey: String): MutableMap<String, Any?> {
        val map = mutableMapOf<String, Any?>()
        map["scannerMode"] = modeKey
        map["device"] = "${Build.MANUFACTURER} ${Build.MODEL}"
        map["androidSdk"] = Build.VERSION.SDK_INT
        map["androidRelease"] = Build.VERSION.RELEASE
        map["gmsVersion"] = try {
            GoogleApiAvailabilityLight.getInstance().getApkVersion(applicationContext)
        } catch (_: Exception) {
            -1
        }
        try {
            val am = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            if (am != null) {
                val memInfo = ActivityManager.MemoryInfo()
                am.getMemoryInfo(memInfo)
                map["availMemMb"] = memInfo.availMem / (1024 * 1024)
                map["totalMemMb"] = memInfo.totalMem / (1024 * 1024)
                map["lowMemory"] = memInfo.lowMemory
            }
        } catch (_: Exception) {
            // Best-effort diagnostics
        }
        try {
            val stat = StatFs(filesDir.absolutePath)
            map["freeStorageMb"] = (stat.availableBlocksLong * stat.blockSizeLong) / (1024 * 1024)
        } catch (_: Exception) {
            // Best-effort diagnostics
        }
        return map
    }

    private fun buildErrorDetails(stage: String, modeKey: String, error: Throwable?): MutableMap<String, Any?> {
        val details = collectDiagnostics(modeKey)
        details["stage"] = stage
        if (error != null) {
            details["exceptionType"] = error.javaClass.name
            details["errorMessage"] = error.message ?: error.localizedMessage ?: ""
            details["stackTrace"] = Log.getStackTraceString(error).take(2000)
            when (error) {
                is MlKitException -> details["mlkitErrorCode"] = error.errorCode
                is ApiException -> details["gmsStatusCode"] = error.statusCode
            }
        }
        return details
    }

    private fun copyUriToPath(uri: Uri, destFile: File) {
        destFile.parentFile?.let { parent ->
            if (!parent.exists()) parent.mkdirs()
        }
        if (uri.scheme == "file" && uri.path != null) {
            FileInputStream(File(uri.path!!)).use { input ->
                FileOutputStream(destFile).use { output ->
                    input.copyTo(output)
                }
            }
            return
        }
        contentResolver.openInputStream(uri)?.use { input ->
            FileOutputStream(destFile).use { output ->
                input.copyTo(output)
            }
        } ?: throw IllegalStateException("Unable to open input stream for $uri")
    }

    private fun saveFileToDownloads(sourceFile: File, fileName: String, mimeType: String): String {
        if (!sourceFile.exists()) {
            throw IllegalStateException("Source file does not exist")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val contentValues = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, contentValues)
                ?: throw IllegalStateException("Failed to create MediaStore Downloads entry")
            try {
                resolver.openOutputStream(uri)?.use { output ->
                    FileInputStream(sourceFile).use { input ->
                        input.copyTo(output)
                    }
                } ?: throw IllegalStateException("Failed to open Downloads output stream")
                contentValues.clear()
                contentValues.put(MediaStore.MediaColumns.IS_PENDING, 0)
                resolver.update(uri, contentValues, null, null)
                return uri.toString()
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        } else {
            @Suppress("DEPRECATION")
            val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            if (!downloadsDir.exists()) downloadsDir.mkdirs()
            var dest = File(downloadsDir, fileName)
            var counter = 1
            val dotIdx = fileName.lastIndexOf('.')
            val base = if (dotIdx > 0) fileName.substring(0, dotIdx) else fileName
            val ext = if (dotIdx > 0) fileName.substring(dotIdx) else ""
            while (dest.exists()) {
                dest = File(downloadsDir, "${base}_$counter$ext")
                counter++
            }
            FileInputStream(sourceFile).use { input ->
                FileOutputStream(dest).use { output ->
                    input.copyTo(output)
                }
            }
            return dest.absolutePath
        }
    }
}
