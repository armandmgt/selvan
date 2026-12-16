package fr.armandmgt.selvan.features.dashboard

import java.io.File

/** The server's golden files (`test/fixtures/api/`), the same ones the Rails tests assert. */
object Golden {
    fun read(name: String): String = File("../../../test/fixtures/api/$name.json").readText()

    fun dashboard(name: String = "dashboard_show") = ApiJson.decodeFromString<Dashboard>(read(name))
}
