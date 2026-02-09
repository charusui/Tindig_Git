package com.example.tindig

import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.tindig.security/volume"
    private var methodChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || keyCode == KeyEvent.KEYCODE_VOLUME_UP) {
            
            // FIX: Only trigger logic on the INITIAL press (repeatCount == 0).
            // This ignores the "machine gun" events when you hold the button down.
            if (event?.repeatCount == 0) {
                val keyName = if (keyCode == KeyEvent.KEYCODE_VOLUME_UP) "volume_up" else "volume_down"
                methodChannel?.invokeMethod(keyName, null)
            }
            
            // Return true to "eat" the event (Stealth Mode - No Slider).
            // Change this to 'return super.onKeyDown(keyCode, event)' if you WANT the slider to show.
            return true 
        }
        return super.onKeyDown(keyCode, event)
    }
}