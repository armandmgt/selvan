package fr.armandmgt.selvan.features.activity

import java.io.File

/** The server's golden files (test/fixtures/api), shared with iOS. Gradle runs tests from `native/android/app`. */
object Golden {
    fun read(name: String): String = File("../../../test/fixtures/api/$name.json").readText()

    fun show() = ActivityDocument.decode(read("activity_show"))
    fun showNoGps() = ActivityDocument.decode(read("activity_show_no_gps"))
    fun showNoSensors() = ActivityDocument.decode(read("activity_show_no_sensors"))
    fun streams() = ActivityStreams.decode(read("activity_streams_long"))
}
