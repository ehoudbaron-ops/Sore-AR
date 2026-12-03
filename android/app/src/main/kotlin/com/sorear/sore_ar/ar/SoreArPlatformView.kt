package com.sorear.sore_ar.ar

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.view.PixelCopy
import android.view.Surface
import android.view.View
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.google.ar.core.Anchor
import com.google.ar.core.ArCoreApk
import com.google.ar.core.Config
import com.google.ar.core.Frame
import com.google.ar.core.HitResult
import com.google.ar.core.Plane
import com.google.ar.core.Point
import com.google.ar.core.Pose
import com.google.ar.core.Session
import com.google.ar.core.TrackingFailureReason
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.CameraNotAvailableException
import com.google.ar.core.exceptions.FatalException
import com.google.ar.core.exceptions.SessionPausedException
import com.google.ar.core.exceptions.UnavailableException
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.UUID
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

private data class AndroidPoint3D(
    val id: String,
    var x: Float,
    var y: Float,
    var z: Float,
    var anchor: Anchor? = null,
    val chainId: Int = 0
)

private data class AndroidSegment3D(
    val id: String,
    val start: AndroidPoint3D,
    val end: AndroidPoint3D,
    val distanceMeters: Float
)

/**
 * Vue ARCore + OpenGL ES 2.0 exposée à Flutter via `AndroidView` (Hybrid Composition).
 */
class SoreArPlatformView(
    private val context: Context,
    private val activity: Activity?,
    private val onFrameState: (Map<String, Any?>) -> Unit
) : PlatformView, GLSurfaceView.Renderer {

    private val glSurfaceView = GLSurfaceView(context)
    private val backgroundRenderer = CameraBackgroundRenderer()
    private val measurementRenderer = Measurement3DRenderer()
    private val mainHandler = Handler(Looper.getMainLooper())

    private val stateLock = Any()
    private val points = mutableListOf<AndroidPoint3D>()
    private val segments = mutableListOf<AndroidSegment3D>()
    private var currentChainId = 0
    private var activeChainHasPoints = false

    private var session: Session? = null
    private var installRequested = false
    private var permissionRequested = false
    private var viewportWidth = 0
    private var viewportHeight = 0
    private var displayGeometryDirty = false

    @Volatile
    private var isActiveTab = true

    @Volatile
    private var pendingAddCallback: ((Map<String, Any?>) -> Unit)? = null

    @Volatile
    private var pendingObjectMeasureCallback: ((Map<String, Any?>) -> Unit)? = null

    @Volatile
    private var isSessionResumed = false

    @Volatile
    private var cameraTextureBound = false

    @Volatile
    private var currentHitPosition: FloatArray? = null

    @Volatile
    private var lastSurfaceNormal: FloatArray? = null

    @Volatile
    private var lastSurfaceOrigin: FloatArray? = null

    @Volatile
    private var lastHitDistance: Float = 0.70f

    @Volatile
    private var currentStatus: String = "initializing"

    private var lastEmitMs: Long = 0L

    private val viewMatrix = FloatArray(16)
    private val projMatrix = FloatArray(16)
    private val vpMatrix = FloatArray(16)
    private val worldVec = FloatArray(4)
    private val clipVec = FloatArray(4)

    init {
        glSurfaceView.preserveEGLContextOnPause = true
        glSurfaceView.setEGLContextClientVersion(2)
        glSurfaceView.setEGLConfigChooser(8, 8, 8, 8, 16, 0)
        glSurfaceView.setRenderer(this)
        glSurfaceView.renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY

        startOrRestartSession()
    }

    override fun getView(): View = glSurfaceView

    override fun dispose() {
        onPause()
        synchronized(stateLock) {
            points.forEach {
                try {
                    it.anchor?.detach()
                } catch (_: Exception) {
                }
            }
            points.clear()
            segments.clear()
            try {
                session?.close()
            } catch (_: Exception) {
            }
            session = null
        }
    }

    fun setArActive(active: Boolean) {
        if (isActiveTab == active) return
        isActiveTab = active
        if (active) {
            onResume()
        } else {
            onPause()
        }
    }

    fun onResume() {
        if (!isActiveTab) return
        startOrRestartSession()
        glSurfaceView.onResume()
    }

    fun onPause() {
        isSessionResumed = false
        glSurfaceView.onPause()
        synchronized(stateLock) {
            try {
                session?.pause()
            } catch (_: Exception) {
            }
        }
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != CAMERA_PERMISSION_CODE) return
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (granted) {
            permissionRequested = false
            startOrRestartSession()
        } else {
            currentStatus = "permission_denied"
            emitStatusOnly()
        }
    }

    fun startOrRestartSession() {
        val availability = ArCoreApk.getInstance().checkAvailability(context)
        if (availability.isTransient) {
            mainHandler.postDelayed({ startOrRestartSession() }, 200)
            return
        }
        if (!availability.isSupported) {
            currentStatus = "unsupported"
            emitStatusOnly()
            return
        }

        val hasCameraPermission = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.CAMERA
        ) == PackageManager.PERMISSION_GRANTED

        if (!hasCameraPermission) {
            if (activity != null && !permissionRequested) {
                permissionRequested = true
                ActivityCompat.requestPermissions(
                    activity,
                    arrayOf(Manifest.permission.CAMERA),
                    CAMERA_PERMISSION_CODE
                )
            } else {
                currentStatus = "permission_denied"
                emitStatusOnly()
            }
            return
        }

        try {
            if (availability != ArCoreApk.Availability.SUPPORTED_INSTALLED && activity != null) {
                val installStatus = ArCoreApk.getInstance().requestInstall(activity, !installRequested)
                if (installStatus == ArCoreApk.InstallStatus.INSTALL_REQUESTED) {
                    installRequested = true
                    return
                }
            }

            synchronized(stateLock) {
                if (session == null) {
                    val newSession = Session(context)
                    val config = Config(newSession).apply {
                        planeFindingMode = Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL
                        updateMode = Config.UpdateMode.LATEST_CAMERA_IMAGE
                        depthMode = Config.DepthMode.DISABLED
                    }
                    newSession.configure(config)
                    session = newSession
                    cameraTextureBound = false
                    displayGeometryDirty = true
                }
                session?.resume()
                isSessionResumed = true
            }
            currentStatus = "initializing"
            emitStatusOnly()
        } catch (_: UnavailableException) {
            isSessionResumed = false
            currentStatus = "unsupported"
            emitStatusOnly()
        } catch (_: CameraNotAvailableException) {
            isSessionResumed = false
            currentStatus = "initializing"
            emitStatusOnly()
        } catch (_: SecurityException) {
            isSessionResumed = false
            currentStatus = "permission_denied"
            emitStatusOnly()
        } catch (e: Exception) {
            Log.e(TAG, "Erreur démarrage session ARCore", e)
            isSessionResumed = false
            currentStatus = "unsupported"
            emitStatusOnly()
        }
    }

    fun openAppSettings() {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", context.packageName, null)
        ).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
    }

    fun addPointAtCenter(callback: (Map<String, Any?>) -> Unit) {
        if (!isSessionResumed) {
            callback(currentStateResponse(placed = false, lastSegmentMeters = null))
            return
        }
        pendingAddCallback = callback
    }

    /**
     * Capture la photo actuelle, détecte l'objet au centre, calcule le champ visuel réel
     * (en mètres à la distance mesurée) et écrit l'image dans cacheDir pour un transfert instantané.
     */
    fun measureObjectInFrame(callback: (Map<String, Any?>) -> Unit) {
        if (!isSessionResumed || viewportWidth <= 0 || viewportHeight <= 0) {
            callback(mapOf("detected" to false))
            return
        }
        pendingObjectMeasureCallback = callback
    }

    fun startNewLine(): Map<String, Any?> {
        synchronized(stateLock) {
            currentChainId += 1
            activeChainHasPoints = false
            return currentStateResponse(placed = false, lastSegmentMeters = null)
        }
    }

    fun undoLastPoint(): Map<String, Any?> {
        synchronized(stateLock) {
            val removed = if (points.isNotEmpty()) points.removeAt(points.size - 1) else null
            removed?.anchor?.let { anchor ->
                glSurfaceView.queueEvent {
                    try {
                        anchor.detach()
                    } catch (_: Exception) {
                    }
                }
            }
            if (removed != null && segments.isNotEmpty() && segments.last().end.id == removed.id) {
                segments.removeAt(segments.size - 1)
            }
            val lastRemaining = points.lastOrNull()
            if (lastRemaining != null) {
                currentChainId = lastRemaining.chainId
                activeChainHasPoints = true
            } else {
                activeChainHasPoints = false
            }
            return currentStateResponse(placed = false, lastSegmentMeters = null)
        }
    }

    fun clearAll() {
        synchronized(stateLock) {
            val anchorsToDetach = points.mapNotNull { it.anchor }
            points.clear()
            segments.clear()
            currentChainId = 0
            activeChainHasPoints = false
            lastSurfaceNormal = null
            lastSurfaceOrigin = null
            if (anchorsToDetach.isNotEmpty()) {
                glSurfaceView.queueEvent {
                    anchorsToDetach.forEach { anchor ->
                        try {
                            anchor.detach()
                        } catch (_: Exception) {
                        }
                    }
                }
            }
        }
    }

    fun captureSnapshot(callback: (ByteArray?) -> Unit) {
        val width = glSurfaceView.width
        val height = glSurfaceView.height
        if (width <= 0 || height <= 0) {
            callback(null)
            return
        }

        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        if (glSurfaceView.holder.surface.isValid) {
            try {
                PixelCopy.request(
                    glSurfaceView,
                    bitmap,
                    { copyResult ->
                        if (copyResult == PixelCopy.SUCCESS) {
                            callback(bitmapToPng(bitmap))
                        } else {
                            bitmap.recycle()
                            captureViaGlReadPixels(width, height, callback)
                        }
                    },
                    mainHandler
                )
                return
            } catch (_: Exception) {
                bitmap.recycle()
            }
        } else {
            bitmap.recycle()
        }

        captureViaGlReadPixels(width, height, callback)
    }

    private fun captureViaGlReadPixels(
        width: Int,
        height: Int,
        callback: (ByteArray?) -> Unit
    ) {
        glSurfaceView.queueEvent {
            val bmp = readGlBitmap(width, height)
            val bytes = bmp?.let { bitmapToPng(it) }
            mainHandler.post { callback(bytes) }
        }
    }

    private fun readGlBitmap(width: Int, height: Int): Bitmap? {
        return try {
            val pixelBuffer = ByteBuffer.allocateDirect(width * height * 4)
                .order(ByteOrder.nativeOrder())
            GLES20.glReadPixels(
                0,
                0,
                width,
                height,
                GLES20.GL_RGBA,
                GLES20.GL_UNSIGNED_BYTE,
                pixelBuffer
            )
            pixelBuffer.rewind()

            val rawPixels = IntArray(width * height)
            pixelBuffer.asIntBuffer().get(rawPixels)

            val flipped = IntArray(width * height)
            for (y in 0 until height) {
                val srcOffset = y * width
                val dstOffset = (height - 1 - y) * width
                for (x in 0 until width) {
                    val rgba = rawPixels[srcOffset + x]
                    val r = rgba and 0xFF
                    val g = (rgba ushr 8) and 0xFF
                    val b = (rgba ushr 16) and 0xFF
                    val a = (rgba ushr 24) and 0xFF
                    flipped[dstOffset + x] = (a shl 24) or (r shl 16) or (g shl 8) or b
                }
            }

            Bitmap.createBitmap(flipped, width, height, Bitmap.Config.ARGB_8888)
        } catch (_: Exception) {
            null
        }
    }

    private fun bitmapToPng(bitmap: Bitmap): ByteArray {
        val stream = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 90, stream)
        bitmap.recycle()
        return stream.toByteArray()
    }

    fun emitStatusOnly() {
        mainHandler.post {
            onFrameState(
                mapOf(
                    "hasSurfaceHit" to (currentHitPosition != null),
                    "isUsingLidar" to false,
                    "trackingStatus" to currentStatus,
                    "activeChainActive" to activeChainHasPoints,
                    "segmentLabels" to emptyList<Map<String, Any?>>(),
                    "pointPositions" to emptyList<Map<String, Any?>>()
                )
            )
        }
    }

    // MARK: - GLSurfaceView.Renderer

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        GLES20.glClearColor(0.05f, 0.05f, 0.06f, 1.0f)
        backgroundRenderer.createOnGlThread()
        measurementRenderer.createOnGlThread()
        cameraTextureBound = false
    }

    override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) {
        GLES20.glViewport(0, 0, width, height)
        viewportWidth = width
        viewportHeight = height
        displayGeometryDirty = true
    }

    override fun onDrawFrame(gl: GL10?) {
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT or GLES20.GL_DEPTH_BUFFER_BIT)

        if (!isSessionResumed || viewportWidth <= 0 || viewportHeight <= 0) {
            return
        }
        if (backgroundRenderer.textureId == -1) {
            return
        }

        val frame: Frame
        val activeSessionRef: Session

        synchronized(stateLock) {
            val activeSession = session ?: return
            if (!isSessionResumed) return
            activeSessionRef = activeSession

            if (displayGeometryDirty) {
                activeSession.setDisplayGeometry(getDisplayRotation(), viewportWidth, viewportHeight)
                displayGeometryDirty = false
            }

            if (!cameraTextureBound) {
                activeSession.setCameraTextureName(backgroundRenderer.textureId)
                cameraTextureBound = true
            }

            frame = try {
                activeSession.update()
            } catch (_: SessionPausedException) {
                return
            } catch (_: CameraNotAvailableException) {
                isSessionResumed = false
                mainHandler.postDelayed({ startOrRestartSession() }, 300)
                return
            } catch (e: FatalException) {
                Log.e(TAG, "ARCore FatalException dans Session.update(), récupération", e)
                recoverSessionAfterFatalError()
                return
            } catch (e: Exception) {
                Log.e(TAG, "Erreur inattendue dans Session.update()", e)
                return
            }

            for (pt in points) {
                val anchor = pt.anchor
                if (anchor != null && anchor.trackingState == TrackingState.TRACKING) {
                    val pose = anchor.pose
                    pt.x = pose.tx()
                    pt.y = pose.ty()
                    pt.z = pose.tz()
                }
            }
        }

        backgroundRenderer.draw(frame)

        val camera = frame.camera
        currentStatus = mapTrackingStatus(camera.trackingState, camera.trackingFailureReason)

        // Même si ARCore est encore en phase d'initialisation, la photo d'objet doit répondre !
        val earlyObjCb = if (camera.trackingState != TrackingState.TRACKING) {
            pendingObjectMeasureCallback
        } else {
            null
        }
        if (earlyObjCb != null) {
            pendingObjectMeasureCallback = null
            camera.getProjectionMatrix(projMatrix, 0, 0.05f, 100.0f)
            val objResult = executeObjectPhotoMeasure(
                distanceMeters = lastHitDistance.coerceIn(0.35f, 2.5f),
                isDistanceEstimated = true
            )
            mainHandler.post { earlyObjCb(objResult) }
        }

        if (camera.trackingState != TrackingState.TRACKING) {
            currentHitPosition = null
            pendingAddCallback?.let { cb ->
                pendingAddCallback = null
                val failResp = synchronized(stateLock) {
                    currentStateResponse(placed = false, lastSegmentMeters = null)
                }
                mainHandler.post { cb(failResp) }
            }
            throttledEmit(null, null, emptyList(), emptyList())
            return
        }

        camera.getViewMatrix(viewMatrix, 0)
        camera.getProjectionMatrix(projMatrix, 0, 0.05f, 100.0f)
        Matrix.multiplyMM(vpMatrix, 0, projMatrix, 0, viewMatrix, 0)

        val activeLastPoint: AndroidPoint3D?
        synchronized(stateLock) {
            activeLastPoint = if (activeChainHasPoints) {
                points.lastOrNull()?.copy()
            } else {
                null
            }
        }

        val hitResolution = resolveCenterHit(frame, camera.pose, activeLastPoint)
        currentHitPosition = hitResolution.position

        // Mesure photo d'objet avec distance AR réelle
        val objCb = pendingObjectMeasureCallback
        if (objCb != null) {
            pendingObjectMeasureCallback = null
            val dx = hitResolution.position[0] - camera.pose.tx()
            val dy = hitResolution.position[1] - camera.pose.ty()
            val dz = hitResolution.position[2] - camera.pose.tz()
            val centerDistance = sqrt(dx * dx + dy * dy + dz * dz).coerceIn(0.20f, 6.0f)
            val objResult = executeObjectPhotoMeasure(
                distanceMeters = centerDistance,
                isDistanceEstimated = !hitResolution.isPlaneHit
            )
            mainHandler.post { objCb(objResult) }
        }

        val addCb = pendingAddCallback
        if (addCb != null) {
            pendingAddCallback = null
            val response = executeAddPointOnGlThread(activeSessionRef, hitResolution)
            mainHandler.post { addCb(response) }
        }

        val activeLastPointAfterAdd: AndroidPoint3D?
        val pointCoords: FloatArray
        val lineCoords: FloatArray
        val projectedSegments = mutableListOf<Map<String, Any?>>()
        val projectedPoints = mutableListOf<Map<String, Any?>>()

        synchronized(stateLock) {
            activeLastPointAfterAdd = if (activeChainHasPoints) {
                points.lastOrNull()?.copy()
            } else {
                null
            }

            pointCoords = FloatArray(points.size * 3)
            for (i in points.indices) {
                val p = points[i]
                pointCoords[i * 3] = p.x
                pointCoords[i * 3 + 1] = p.y
                pointCoords[i * 3 + 2] = p.z

                projectedPoints.add(
                    projectToNormalizedScreen(
                        p.x,
                        p.y,
                        p.z,
                        vpMatrix,
                        keepOffscreenDirection = false
                    )
                )
            }

            lineCoords = FloatArray(segments.size * 6)
            for (i in segments.indices) {
                val s = segments[i]
                lineCoords[i * 6] = s.start.x
                lineCoords[i * 6 + 1] = s.start.y
                lineCoords[i * 6 + 2] = s.start.z
                lineCoords[i * 6 + 3] = s.end.x
                lineCoords[i * 6 + 4] = s.end.y
                lineCoords[i * 6 + 5] = s.end.z

                val midX = (s.start.x + s.end.x) * 0.5f
                val midY = (s.start.y + s.end.y) * 0.5f
                val midZ = (s.start.z + s.end.z) * 0.5f
                val dist = distance3D(s.start, s.end)

                projectedSegments.add(
                    mapOf(
                        "segmentId" to s.id,
                        "distanceMeters" to dist.toDouble(),
                        "midpoint" to projectToNormalizedScreen(
                            midX,
                            midY,
                            midZ,
                            vpMatrix,
                            keepOffscreenDirection = false
                        )
                    )
                )
            }
        }

        measurementRenderer.drawPointsAndLines(vpMatrix, pointCoords, lineCoords)

        val previewDistance = if (activeLastPointAfterAdd != null) {
            val dx = hitResolution.position[0] - activeLastPointAfterAdd.x
            val dy = hitResolution.position[1] - activeLastPointAfterAdd.y
            val dz = hitResolution.position[2] - activeLastPointAfterAdd.z
            sqrt(dx * dx + dy * dy + dz * dz).toDouble()
        } else {
            null
        }

        val lastPointScreen = activeLastPointAfterAdd?.let {
            projectToNormalizedScreen(
                it.x,
                it.y,
                it.z,
                vpMatrix,
                keepOffscreenDirection = true
            )
        }

        throttledEmit(lastPointScreen, previewDistance, projectedSegments, projectedPoints)
    }

    /**
     * Sauvegarde la photo dans `cacheDir`, détecte l'objet central de l'intérieur vers l'extérieur,
     * et calcule les dimensions réelles de la scène via la matrice de projection ARCore.
     */
    private fun executeObjectPhotoMeasure(
        distanceMeters: Float,
        isDistanceEstimated: Boolean
    ): Map<String, Any?> {
        val rawBmp = readGlBitmap(viewportWidth, viewportHeight)
            ?: return mapOf("detected" to false)

        val normBox = detectCentralObjectBox(rawBmp)

        // Sauvegarde JPEG rapide dans le cache (quelques Ko au lieu de 3 Mo sur MethodChannel)
        val outFile = File(context.cacheDir, "obj_${System.currentTimeMillis()}.jpg")
        try {
            val targetW = min(720, rawBmp.width)
            val targetH = max(1, (targetW.toFloat() * rawBmp.height / rawBmp.width).toInt())
            val resized = Bitmap.createScaledBitmap(rawBmp, targetW, targetH, true)
            FileOutputStream(outFile).use { fos ->
                resized.compress(Bitmap.CompressFormat.JPEG, 90, fos)
            }
            if (resized !== rawBmp) resized.recycle()
        } catch (_: Exception) {
            rawBmp.recycle()
            return mapOf("detected" to false)
        }
        rawBmp.recycle()

        val p00 = if (abs(projMatrix[0]) > 0.1f) abs(projMatrix[0]) else 1.85f
        val p11 = if (abs(projMatrix[5]) > 0.1f) abs(projMatrix[5]) else (p00 * viewportWidth / max(1, viewportHeight))

        val visibleWidthMeters = (2.0 * distanceMeters / p00).coerceIn(0.08, 12.0)
        val visibleHeightMeters = (2.0 * distanceMeters / p11).coerceIn(0.08, 16.0)

        val widthMeters = ((normBox.right - normBox.left) * visibleWidthMeters)
        val heightMeters = ((normBox.bottom - normBox.top) * visibleHeightMeters)

        return mapOf(
            "detected" to true,
            "imagePath" to outFile.absolutePath,
            "left" to normBox.left.toDouble(),
            "top" to normBox.top.toDouble(),
            "right" to normBox.right.toDouble(),
            "bottom" to normBox.bottom.toDouble(),
            "visibleWidthMeters" to visibleWidthMeters,
            "visibleHeightMeters" to visibleHeightMeters,
            "widthMeters" to widthMeters,
            "heightMeters" to heightMeters,
            "distanceMeters" to distanceMeters.toDouble(),
            "aspectRatio" to (viewportWidth.toDouble() / max(1, viewportHeight)),
            "isEstimatedDistance" to isDistanceEstimated
        )
    }

    private data class NormalizedBox(
        val left: Float,
        val top: Float,
        val right: Float,
        val bottom: Float
    )

    /**
     * Détecte le rectangle de l'objet centré en balayant du CENTRE vers l'extérieur
     * afin d'ignorer les bords de table ou meubles périphériques.
     */
    private fun detectCentralObjectBox(bitmap: Bitmap): NormalizedBox {
        val w = 160
        val h = max(96, (160f * bitmap.height / max(1, bitmap.width)).toInt())
        val scaled = Bitmap.createScaledBitmap(bitmap, w, h, true)
        val pixels = IntArray(w * h)
        scaled.getPixels(pixels, 0, w, 0, 0, w, h)
        scaled.recycle()

        val luma = FloatArray(w * h)
        for (i in pixels.indices) {
            val c = pixels[i]
            luma[i] = 0.299f * Color.red(c) + 0.587f * Color.green(c) + 0.114f * Color.blue(c)
        }

        val edge = FloatArray(w * h)
        var sumEdge = 0f
        for (y in 1 until h - 1) {
            for (x in 1 until w - 1) {
                val gx = -luma[(y - 1) * w + (x - 1)] + luma[(y - 1) * w + (x + 1)] -
                    2f * luma[y * w + (x - 1)] + 2f * luma[y * w + (x + 1)] -
                    luma[(y + 1) * w + (x - 1)] + luma[(y + 1) * w + (x + 1)]
                val gy = -luma[(y - 1) * w + (x - 1)] - 2f * luma[(y - 1) * w + x] -
                    luma[(y - 1) * w + (x + 1)] +
                    luma[(y + 1) * w + (x - 1)] + 2f * luma[(y + 1) * w + x] +
                    luma[(y + 1) * w + (x + 1)]
                val mag = sqrt(gx * gx + gy * gy)
                edge[y * w + x] = mag
                sumEdge += mag
            }
        }

        val meanEdge = sumEdge / (w * h)
        val threshold = max(24f, meanEdge * 1.35f)

        val cx = w / 2
        val cy = h / 2
        val bandHalfW = (w * 0.26f).toInt()
        val bandHalfH = (h * 0.22f).toInt()

        val minX = max(2, (w * 0.12f).toInt())
        val maxX = min(w - 3, (w * 0.88f).toInt())
        val minY = max(2, (h * 0.15f).toInt())
        val maxY = min(h - 3, (h * 0.82f).toInt())

        // Balaye horizontalement dans la bande centrale verticale
        val colHits = FloatArray(w)
        for (x in minX..maxX) {
            var count = 0f
            for (y in max(minY, cy - bandHalfH)..min(maxY, cy + bandHalfH)) {
                if (edge[y * w + x] > threshold) count += 1f
            }
            colHits[x] = count
        }

        // Balaye verticalement dans la bande centrale horizontale
        val rowHits = FloatArray(h)
        for (y in minY..maxY) {
            var count = 0f
            for (x in max(minX, cx - bandHalfW)..min(maxX, cx + bandHalfW)) {
                if (edge[y * w + x] > threshold) count += 1f
            }
            rowHits[y] = count
        }

        val minColReq = max(3f, bandHalfH * 0.22f)
        val minRowReq = max(3f, bandHalfW * 0.22f)

        val offsetMinX = (w * 0.08f).toInt()
        val offsetMinY = (h * 0.07f).toInt()

        var leftX = cx - (w * 0.22f).toInt()
        var bestLeftScore = -1f
        for (x in (cx - offsetMinX) downTo minX) {
            if (colHits[x] >= minColReq && colHits[x] > bestLeftScore) {
                bestLeftScore = colHits[x]
                leftX = x
            }
        }

        var rightX = cx + (w * 0.22f).toInt()
        var bestRightScore = -1f
        for (x in (cx + offsetMinX)..maxX) {
            if (colHits[x] >= minColReq && colHits[x] > bestRightScore) {
                bestRightScore = colHits[x]
                rightX = x
            }
        }

        var topY = cy - (h * 0.18f).toInt()
        var bestTopScore = -1f
        for (y in (cy - offsetMinY) downTo minY) {
            if (rowHits[y] >= minRowReq && rowHits[y] > bestTopScore) {
                bestTopScore = rowHits[y]
                topY = y
            }
        }

        var bottomY = cy + (h * 0.18f).toInt()
        var bestBottomScore = -1f
        for (y in (cy + offsetMinY)..maxY) {
            if (rowHits[y] >= minRowReq && rowHits[y] > bestBottomScore) {
                bestBottomScore = rowHits[y]
                bottomY = y
            }
        }

        val left = (leftX.toFloat() / w).coerceIn(0.12f, 0.42f)
        val right = (rightX.toFloat() / w).coerceIn(0.58f, 0.88f)
        val top = (topY.toFloat() / h).coerceIn(0.15f, 0.43f)
        val bottom = (bottomY.toFloat() / h).coerceIn(0.57f, 0.82f)

        return NormalizedBox(left = left, top = top, right = right, bottom = bottom)
    }

    private fun executeAddPointOnGlThread(
        activeSession: Session,
        hitResolution: ResolvedHit
    ): Map<String, Any?> {
        val anchor: Anchor? = try {
            if (hitResolution.hitResult != null) {
                hitResolution.hitResult.createAnchor()
            } else {
                activeSession.createAnchor(
                    Pose.makeTranslation(
                        hitResolution.position[0],
                        hitResolution.position[1],
                        hitResolution.position[2]
                    )
                )
            }
        } catch (_: Exception) {
            null
        }

        val anchorPose = anchor?.pose
        val px = anchorPose?.tx() ?: hitResolution.position[0]
        val py = anchorPose?.ty() ?: hitResolution.position[1]
        val pz = anchorPose?.tz() ?: hitResolution.position[2]

        val point = AndroidPoint3D(
            id = UUID.randomUUID().toString(),
            x = px,
            y = py,
            z = pz,
            anchor = anchor,
            chainId = currentChainId
        )

        var lastSegmentMeters: Double? = null
        val resp: Map<String, Any?>

        synchronized(stateLock) {
            val prevInSameChain = points.lastOrNull()?.takeIf {
                activeChainHasPoints && it.chainId == currentChainId
            }
            points.add(point)
            activeChainHasPoints = true

            if (prevInSameChain != null) {
                val dist = distance3D(prevInSameChain, point)
                if (dist > 0.0005f) {
                    segments.add(
                        AndroidSegment3D(
                            id = UUID.randomUUID().toString(),
                            start = prevInSameChain,
                            end = point,
                            distanceMeters = dist
                        )
                    )
                    lastSegmentMeters = dist.toDouble()
                }
            }
            resp = currentStateResponse(placed = true, lastSegmentMeters = lastSegmentMeters)
        }

        return resp
    }

    private fun currentStateResponse(
        placed: Boolean,
        lastSegmentMeters: Double?
    ): Map<String, Any?> {
        val map = mutableMapOf<String, Any?>(
            "placed" to placed,
            "pointCount" to points.size,
            "segmentCount" to segments.size,
            "activeChainActive" to activeChainHasPoints
        )
        if (lastSegmentMeters != null) {
            map["lastSegmentMeters"] = lastSegmentMeters
        }
        return map
    }

    private fun recoverSessionAfterFatalError() {
        isSessionResumed = false
        try {
            session?.close()
        } catch (_: Exception) {
        }
        session = null
        cameraTextureBound = false
        mainHandler.postDelayed({ startOrRestartSession() }, 250)
    }

    private data class ResolvedHit(
        val position: FloatArray,
        val hitResult: HitResult?,
        val isPlaneHit: Boolean
    )

    private fun resolveCenterHit(
        frame: Frame,
        cameraPose: Pose,
        activeLastPoint: AndroidPoint3D?
    ): ResolvedHit {
        val cx = viewportWidth * 0.5f
        val cy = viewportHeight * 0.5f

        val offsets = arrayOf(
            0f to 0f,
            24f to 0f,
            -24f to 0f,
            0f to 24f,
            0f to -24f
        )

        for ((ox, oy) in offsets) {
            val hits = frame.hitTest(cx + ox, cy + oy)
            for (hit in hits) {
                val trackable = hit.trackable
                if (trackable is Plane &&
                    trackable.isPoseInPolygon(hit.hitPose) &&
                    trackable.trackingState == TrackingState.TRACKING
                ) {
                    val pose = hit.hitPose
                    val dist = distanceCamToPose(cameraPose, pose)
                    if (dist in 0.20f..10.0f) {
                        val pos = floatArrayOf(pose.tx(), pose.ty(), pose.tz())
                        val normal = trackable.centerPose.yAxis
                        lastHitDistance = dist
                        lastSurfaceNormal = floatArrayOf(normal[0], normal[1], normal[2])
                        lastSurfaceOrigin = pos
                        return ResolvedHit(pos, hit, isPlaneHit = true)
                    }
                }
            }
        }

        val centerHits = frame.hitTest(cx, cy)
        for (hit in centerHits) {
            val trackable = hit.trackable
            if (trackable is Point && trackable.trackingState == TrackingState.TRACKING) {
                val pose = hit.hitPose
                val dist = distanceCamToPose(cameraPose, pose)
                val isOutlierJump = activeLastPoint != null &&
                    (dist > lastHitDistance * 2.4f || dist < lastHitDistance * 0.35f)
                if (dist in 0.25f..8.0f && !isOutlierJump) {
                    val pos = floatArrayOf(pose.tx(), pose.ty(), pose.tz())
                    lastHitDistance = dist
                    if (lastSurfaceNormal == null) {
                        val normal = pose.yAxis
                        lastSurfaceNormal = floatArrayOf(normal[0], normal[1], normal[2])
                        lastSurfaceOrigin = pos
                    }
                    return ResolvedHit(pos, hit, isPlaneHit = false)
                }
            }
        }

        val zAxis = cameraPose.zAxis
        val dirX = -zAxis[0]
        val dirY = -zAxis[1]
        val dirZ = -zAxis[2]

        val planeNormal = lastSurfaceNormal
        val planeOrigin = lastSurfaceOrigin ?: activeLastPoint?.let {
            floatArrayOf(it.x, it.y, it.z)
        }
        if (planeNormal != null && planeOrigin != null) {
            val denom = dirX * planeNormal[0] + dirY * planeNormal[1] + dirZ * planeNormal[2]
            if (abs(denom) > 0.12f) {
                val num = (planeOrigin[0] - cameraPose.tx()) * planeNormal[0] +
                    (planeOrigin[1] - cameraPose.ty()) * planeNormal[1] +
                    (planeOrigin[2] - cameraPose.tz()) * planeNormal[2]
                val t = num / denom
                if (t in 0.25f..12.0f) {
                    lastHitDistance = t
                    return ResolvedHit(
                        floatArrayOf(
                            cameraPose.tx() + dirX * t,
                            cameraPose.ty() + dirY * t,
                            cameraPose.tz() + dirZ * t
                        ),
                        null,
                        isPlaneHit = false
                    )
                }
            }
        }

        val fallbackDepth = lastHitDistance.coerceIn(0.4f, 4.0f)
        return ResolvedHit(
            floatArrayOf(
                cameraPose.tx() + dirX * fallbackDepth,
                cameraPose.ty() + dirY * fallbackDepth,
                cameraPose.tz() + dirZ * fallbackDepth
            ),
            null,
            isPlaneHit = false
        )
    }

    private fun distanceCamToPose(cameraPose: Pose, pose: Pose): Float {
        val dx = pose.tx() - cameraPose.tx()
        val dy = pose.ty() - cameraPose.ty()
        val dz = pose.tz() - cameraPose.tz()
        return sqrt(dx * dx + dy * dy + dz * dz)
    }

    private fun projectToNormalizedScreen(
        x: Float,
        y: Float,
        z: Float,
        vpMatrix: FloatArray,
        keepOffscreenDirection: Boolean
    ): Map<String, Any> {
        worldVec[0] = x
        worldVec[1] = y
        worldVec[2] = z
        worldVec[3] = 1.0f
        Matrix.multiplyMV(clipVec, 0, vpMatrix, 0, worldVec, 0)

        val w = clipVec[3]
        if (w <= 0.05f) {
            if (!keepOffscreenDirection) {
                return mapOf("x" to 0.5, "y" to 0.5, "isVisible" to false)
            }
            val dirX = clipVec[0]
            val dirY = clipVec[1]
            val norm = sqrt(dirX * dirX + dirY * dirY).coerceAtLeast(0.001f)
            val edgeNdcX = (dirX / norm) * 2.5f
            val edgeNdcY = (dirY / norm) * 2.5f
            return mapOf(
                "x" to ((edgeNdcX + 1.0f) * 0.5f).toDouble(),
                "y" to ((1.0f - edgeNdcY) * 0.5f).toDouble(),
                "isVisible" to true
            )
        }

        val ndcX = clipVec[0] / w
        val ndcY = clipVec[1] / w
        val nx = ((ndcX + 1.0f) * 0.5f).toDouble()
        val ny = ((1.0f - ndcY) * 0.5f).toDouble()
        val visible = keepOffscreenDirection || (nx in -0.05..1.05 && ny in -0.05..1.05)
        return mapOf("x" to nx, "y" to ny, "isVisible" to visible)
    }

    private fun throttledEmit(
        lastPointScreenPos: Map<String, Any>?,
        previewDistanceMeters: Double?,
        segmentLabels: List<Map<String, Any?>>,
        pointPositions: List<Map<String, Any?>>
    ) {
        val now = System.currentTimeMillis()
        if (now - lastEmitMs < 33L) return
        lastEmitMs = now

        val payload = mutableMapOf<String, Any?>(
            "hasSurfaceHit" to (currentHitPosition != null),
            "isUsingLidar" to false,
            "trackingStatus" to currentStatus,
            "activeChainActive" to activeChainHasPoints,
            "segmentLabels" to segmentLabels,
            "pointPositions" to pointPositions
        )
        if (lastPointScreenPos != null) {
            payload["lastPointScreenPos"] = lastPointScreenPos
        }
        if (previewDistanceMeters != null) {
            payload["previewDistanceMeters"] = previewDistanceMeters
        }

        mainHandler.post { onFrameState(payload) }
    }

    private fun mapTrackingStatus(
        state: TrackingState,
        failureReason: TrackingFailureReason
    ): String {
        if (state == TrackingState.TRACKING) return "tracking"
        return when (failureReason) {
            TrackingFailureReason.INSUFFICIENT_LIGHT -> "limited_light"
            TrackingFailureReason.EXCESSIVE_MOTION -> "limited_motion"
            TrackingFailureReason.INSUFFICIENT_FEATURES -> "limited_features"
            else -> "initializing"
        }
    }

    private fun getDisplayRotation(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            activity?.display?.rotation ?: Surface.ROTATION_0
        } else {
            @Suppress("DEPRECATION")
            val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
            @Suppress("DEPRECATION")
            wm.defaultDisplay.rotation
        }
    }

    private fun distance3D(a: AndroidPoint3D, b: AndroidPoint3D): Float {
        val dx = b.x - a.x
        val dy = b.y - a.y
        val dz = b.z - a.z
        return sqrt(dx * dx + dy * dy + dz * dz)
    }

    companion object {
        private const val TAG = "SoreArPlatformView"
        const val CAMERA_PERMISSION_CODE = 1001
    }
}

class SoreArViewFactory(
    private val activity: Activity,
    private val onViewCreated: (SoreArPlatformView) -> Unit
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val view = SoreArPlatformView(context, activity) { payload ->
            onFrameStateCallback?.invoke(payload)
        }
        onViewCreated(view)
        return view
    }

    var onFrameStateCallback: ((Map<String, Any?>) -> Unit)? = null
}
