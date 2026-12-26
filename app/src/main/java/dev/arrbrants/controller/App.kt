package dev.arrbrants.controller

import android.app.Application
import dev.arrbrants.controller.agent.AdbBackend
import dev.arrbrants.controller.agent.Shell
import dev.arrbrants.controller.data.AppPrefs
import dev.arrbrants.controller.util.AppExecutors

class App : Application() {
    override fun onCreate() {
        super.onCreate()
        Shell.init(this)
        if (AppPrefs.shellMode(this) == "adb") {
            AppExecutors.io { AdbBackend.connect(this) }
        }
    }
}
