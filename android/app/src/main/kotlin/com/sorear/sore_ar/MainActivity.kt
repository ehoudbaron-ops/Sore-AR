package com.sorear.sore_ar

import android.content.Context
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import androidx.core.content.FileProvider
import com.sorear.sore_ar.ar.SoreArPlatformView
import com.sorear.sore_ar.ar.SoreArViewFactory
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var activeArView: SoreArPlatformView? = null
    private var eventSink: EventChannel.EventSink? = null
    private lateinit var viewFactory: SoreArViewFactory
    private var sensorHandler: LevelSensorHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        viewFactory = SoreArViewFactory(this) { createdView ->
            activeArView = createdView
        }
        viewFactory.onFrameStateCallback = { payload ->
            eventSink?.success(payload)
        }

        flutterEngine.platformViewsController.registry.registerViewFactory(
            "sore_ar/ar_view",
            viewFactory
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sore_ar/ar_method")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "addPointAtCenter" -> {
                        val arView = activeArView
                        if (arView == null) {
                            result.success(
                                mapOf("placed" to false, "pointCount" to 0, "segmentCount" to 0)
                            )
                        } else {
                            arView.addPointAtCenter { response ->
                                result.success(response)
                            }
                        }
                    }
                    "measureObjectInFrame" -> {
                        val arView = activeArView
                        if (arView == null) {
                            result.success(mapOf("detected" to false))
                        } else {
                            arView.measureObjectInFrame { response ->
                                result.success(response)
                            }
                        }
                    }
                    "setArActive" -> {
                        val active = call.argument<Boolean>("active") ?: true
                        activeArView?.setArActive(active)
                        result.success(null)
                    }
                    "undoLastPoint" -> result.success(
                        activeArView?.undoLastPoint()
                            ?: mapOf("placed" to false, "pointCount" to 0, "segmentCount" to 0)
                    )
                    "startNewLine" -> result.success(
                        activeArView?.startNewLine()
                            ?: mapOf("placed" to false, "pointCount" to 0, "segmentCount" to 0)
                    )
                    "clearAll" -> {
                        activeArView?.clearAll()
                        result.success(null)
                    }
                    "retrySession" -> {
                        activeArView?.startOrRestartSession()
                        result.success(null)
                    }
                    "openAppSettings" -> {
                        activeArView?.openAppSettings()
                        result.success(null)
                    }
                    "captureSnapshot" -> {
                        val arView = activeArView
                        if (arView == null) {
                            result.success(null)
                        } else {
                            arView.captureSnapshot { pngBytes ->
                                result.success(pngBytes)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "sore_ar/ar_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    activeArView?.emitStatusOnly()
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        val prefs = getSharedPreferences("sore_ar_prefs", Context.MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sore_ar/prefs")
            .setMethodCallHandler { call, result ->
                val key = call.argument<String>("key") ?: ""
                when (call.method) {
                    "getString" -> result.success(prefs.getString(key, null))
                    "setString" -> {
                        val value = call.argument<String>("value")
                        prefs.edit().putString(key, value).apply()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        sensorHandler = LevelSensorHandler(this)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "sore_ar/sensors")
            .setStreamHandler(sensorHandler)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sore_ar/storage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDocumentsPath" -> result.success(filesDir.absolutePath)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sore_ar/share")
            .setMethodCallHandler { call, result ->
                if (call.method == "shareCapture") {
                    val filePath = call.argument<String>("filePath")
                    val text = call.argument<String>("text") ?: ""
                    val title = call.argument<String>("title") ?: "Sore/AR"
                    shareCapture(filePath, text, title)
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun shareCapture(filePath: String?, text: String, title: String) {
        val intent = Intent(Intent.ACTION_SEND).apply {
            putExtra(Intent.EXTRA_SUBJECT, title)
            putExtra(Intent.EXTRA_TEXT, text)
            if (!filePath.isNullOrBlank()) {
                val file = File(filePath)
                if (file.exists()) {
                    val uri = FileProvider.getUriForFile(
                        this@MainActivity,
                        "$packageName.fileprovider",
                        file
                    )
                    type = "image/png"
                    putExtra(Intent.EXTRA_STREAM, uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                } else {
                    type = "text/plain"
                }
            } else {
                type = "text/plain"
            }
        }
        startActivity(Intent.createChooser(intent, title))
    }

    override fun onResume() {
        super.onResume()
        activeArView?.onResume()
        sensorHandler?.resume()
    }

    override fun onPause() {
        sensorHandler?.pause()
        activeArView?.onPause()
        super.onPause()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        activeArView?.onRequestPermissionsResult(requestCode, grantResults)
    }
}

private class LevelSensorHandler(context: Context) :
    EventChannel.StreamHandler, SensorEventListener {

    private val sensorManager =
        context.getSystemService(Context.SENSOR_SERVICE) as SensorManager

    // Utilise TYPE_GAME_ROTATION_VECTOR (fusion gyroscope + accéléromètre sans dérive magnétique)
    // pour une inclinaison stable au dixième de degré sans tremblement.
    private val rotationSensor: Sensor? =
        sensorManager.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
    private val fallbackSensor: Sensor? =
        sensorManager.getDefaultSensor(Sensor.TYPE_GRAVITY)
            ?: sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)

    private val activeSensor: Sensor? = rotationSensor ?: fallbackSensor
    private val rotationMatrix = FloatArray(9)

    private var sink: EventChannel.EventSink? = null
    private var isListening = false

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        if (activeSensor == null) {
            events?.error("NO_SENSOR", "Capteur d'inclinaison indisponible", null)
            return
        }
        resume()
    }

    override fun onCancel(arguments: Any?) {
        pause()
        sink = null
    }

    fun resume() {
        if (sink != null && !isListening && activeSensor != null) {
            isListening = sensorManager.registerListener(
                this,
                activeSensor,
                SensorManager.SENSOR_DELAY_UI
            )
        }
    }

    fun pause() {
        if (isListening) {
            sensorManager.unregisterListener(this)
            isListening = false
        }
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event == null) return
        val gx: Double
        val gy: Double
        val gz: Double

        if (event.sensor.type == Sensor.TYPE_GAME_ROTATION_VECTOR) {
            SensorManager.getRotationMatrixFromVector(rotationMatrix, event.values)
            gx = rotationMatrix[6].toDouble()
            gy = rotationMatrix[7].toDouble()
            gz = rotationMatrix[8].toDouble()
        } else {
            if (event.values.size < 3) return
            gx = event.values[0].toDouble()
            gy = event.values[1].toDouble()
            gz = event.values[2].toDouble()
        }

        if (!gx.isFinite() || !gy.isFinite() || !gz.isFinite()) return
        sink?.success(
            mapOf(
                "gx" to gx,
                "gy" to gy,
                "gz" to gz
            )
        )
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
