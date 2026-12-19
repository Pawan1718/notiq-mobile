package com.notiq.notiq_mobile

import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var chatSoundChannel: MethodChannel? = null
    private var soundPool: SoundPool? = null
    private val loadedSounds = mutableSetOf<Int>()
    private var incomingSound = 0
    private var sentSound = 0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val pool = SoundPool.Builder()
            .setMaxStreams(1)
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            .build()
        soundPool = pool
        pool.setOnLoadCompleteListener { _, sample, status ->
            if (status == 0) loadedSounds.add(sample)
        }
        incomingSound = pool.load(this, R.raw.chat_pop, 1)
        sentSound = pool.load(this, R.raw.chat_tick, 1)
        chatSoundChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notiq/chat_sounds")
        chatSoundChannel?.setMethodCallHandler { call, result ->
            val sound = when (call.method) {
                "incoming" -> incomingSound
                "sent" -> sentSound
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            val audio = getSystemService(AudioManager::class.java)
            if (audio?.ringerMode == AudioManager.RINGER_MODE_NORMAL && sound in loadedSounds) {
                pool.play(sound, 0.65f, 0.65f, 1, 0, 1f)
            }
            result.success(null)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        chatSoundChannel?.setMethodCallHandler(null)
        chatSoundChannel = null
        soundPool?.release()
        soundPool = null
        loadedSounds.clear()
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
