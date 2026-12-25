package com.example.prayer_tracker

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Surface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs
import kotlin.math.sqrt

private const val PERMISSION = Manifest.permission.ACCESS_COARSE_LOCATION
private const val PERMISSION_CODE = 7201
private const val FRESH_ENOUGH_MS = 30 * 60 * 1000L
private const val WAIT_MS = 12_000L

// Compass readings, measured from true north. The sensor points to magnetic
// north, so the difference at the given place is added.
class CompassStream(private val activity: Activity) :
    EventChannel.StreamHandler, SensorEventListener {

    private val sensors = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var sink: EventChannel.EventSink? = null
    private var declination = 0f
    private var expectedField = 0f // microtesla
    private var disturbed = false
    private var accuracy = SensorManager.SENSOR_STATUS_ACCURACY_HIGH
    private val matrix = FloatArray(9)
    private val turned = FloatArray(9)
    private val angles = FloatArray(3)

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        val place = arguments as Map<*, *>
        val field = GeomagneticField(
            (place["lat"] as Double).toFloat(),
            (place["lon"] as Double).toFloat(),
            0f,
            System.currentTimeMillis()
        )
        declination = field.declination
        expectedField = field.fieldStrength / 1000f
        val rotation = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        val magnet = sensors.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)
        if (rotation == null || magnet == null) {
            events.error("no_compass", "This phone has no compass", null)
            return
        }
        sink = events
        sensors.registerListener(this, rotation, SensorManager.SENSOR_DELAY_UI)
        sensors.registerListener(this, magnet, SensorManager.SENSOR_DELAY_UI)
    }

    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        sink = null
    }

    override fun onAccuracyChanged(sensor: Sensor, value: Int) {
        if (sensor.type == Sensor.TYPE_MAGNETIC_FIELD) accuracy = value
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.sensor.type == Sensor.TYPE_MAGNETIC_FIELD) {
            val (x, y, z) = event.values
            // Metal or a magnet nearby makes the field too strong or too weak
            disturbed = abs(sqrt(x * x + y * y + z * z) - expectedField) > expectedField * 0.35f
            return
        }
        SensorManager.getRotationMatrixFromVector(matrix, event.values)
        @Suppress("DEPRECATION")
        val (axisX, axisY) = when (activity.windowManager.defaultDisplay.rotation) {
            Surface.ROTATION_90 -> SensorManager.AXIS_Y to SensorManager.AXIS_MINUS_X
            Surface.ROTATION_180 -> SensorManager.AXIS_MINUS_X to SensorManager.AXIS_MINUS_Y
            Surface.ROTATION_270 -> SensorManager.AXIS_MINUS_Y to SensorManager.AXIS_X
            else -> SensorManager.AXIS_X to SensorManager.AXIS_Y
        }
        SensorManager.remapCoordinateSystem(matrix, axisX, axisY, turned)
        SensorManager.getOrientation(turned, angles)
        sink?.success(
            mapOf(
                "heading" to Math.toDegrees(angles[0].toDouble()) + declination,
                "tilt" to Math.toDegrees(
                    kotlin.math.acos(turned[8].coerceIn(-1f, 1f).toDouble())
                ),
                "weak" to (disturbed || accuracy <= SensorManager.SENSOR_STATUS_ACCURACY_LOW)
            )
        )
    }
}

// The phone's rough location (about 2 km), only after the user asks for it.
// That is far more exact than the direction needs.
class PlaceFinder(private val activity: Activity) {
    private val locations = activity.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private var waiting: MethodChannel.Result? = null

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "prayer_tracker/location").setMethodCallHandler { call, result ->
            when {
                call.method == "allowed" -> result.success(isAllowed())
                call.method != "find" -> result.notImplemented()
                waiting != null -> result.error("busy", "Already looking", null)
                else -> {
                    waiting = result
                    if (isAllowed()) find()
                    else activity.requestPermissions(arrayOf(PERMISSION), PERMISSION_CODE)
                }
            }
        }
    }

    private fun isAllowed() =
        activity.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED

    fun onPermissionResult(code: Int): Boolean {
        if (code != PERMISSION_CODE) return false
        if (isAllowed()) find() else fail("denied")
        return true
    }

    private fun fail(why: String) {
        waiting?.error(why, null, null)
        waiting = null
    }

    private fun found(place: Location) {
        waiting?.success(mapOf("lat" to place.latitude, "lon" to place.longitude))
        waiting = null
    }

    private fun find() {
        try {
            // GPS needs the exact-location permission, so it is not used
            val providers = locations.getProviders(true).filter { it != LocationManager.GPS_PROVIDER }
            val newest = providers.mapNotNull { locations.getLastKnownLocation(it) }
                .maxByOrNull { it.time }
            if (newest != null && System.currentTimeMillis() - newest.time < FRESH_ENOUGH_MS) {
                return found(newest)
            }
            val active = providers.filter { it != LocationManager.PASSIVE_PROVIDER }
            val provider = when {
                Build.VERSION.SDK_INT >= 31 && LocationManager.FUSED_PROVIDER in active ->
                    LocationManager.FUSED_PROVIDER
                else -> active.firstOrNull()
            } ?: return if (newest != null) found(newest) else fail("off")

            val handler = Handler(Looper.getMainLooper())
            val listener = object : LocationListener {
                override fun onLocationChanged(place: Location) {
                    handler.removeCallbacksAndMessages(null)
                    locations.removeUpdates(this)
                    found(place)
                }
                override fun onProviderDisabled(provider: String) {}
                override fun onProviderEnabled(provider: String) {}
                @Deprecated("Deprecated in Java")
                override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            }
            locations.requestLocationUpdates(provider, 0L, 0f, listener, Looper.getMainLooper())
            handler.postDelayed({
                locations.removeUpdates(listener)
                if (newest != null) found(newest) else fail("not_found")
            }, WAIT_MS)
        } catch (e: SecurityException) {
            fail("denied")
        } catch (e: IllegalArgumentException) {
            fail("off")
        }
    }
}
