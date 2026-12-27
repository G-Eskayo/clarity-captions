package com.gileskayo.seal.testapp

import android.app.Application
import android.util.Log
import com.gileskayo.seal.measure.ConversationMeter

/** Before anything else in a new process: finish any conversation the last process left open (crash, ANR, kill). */
class SealTestApp : Application() {
    override fun onCreate() {
        super.onCreate()
        try { ConversationMeter.onAppStart(this) } catch (t: Throwable) { Log.w("SealTestApp", "exit recovery failed: ${t.javaClass.simpleName}") }
    }
}
