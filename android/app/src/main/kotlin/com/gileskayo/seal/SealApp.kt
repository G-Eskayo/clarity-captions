package com.gileskayo.seal

import android.app.Application
import android.util.Log
import com.gileskayo.seal.measure.ConversationMeter

/** Before anything else in a new process: finish any conversation the last process left open (crash, ANR, kill). */
class SealApp : Application() {
    override fun onCreate() {
        super.onCreate()
        try { ConversationMeter.onAppStart(this) } catch (t: Throwable) { Log.w("SealSpeak", "exit recovery failed: ${t.javaClass.simpleName}") }
    }
}
