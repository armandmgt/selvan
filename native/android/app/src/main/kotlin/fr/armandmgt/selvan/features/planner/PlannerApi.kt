package fr.armandmgt.selvan.features.planner

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.io.IOException
import kotlin.coroutines.resume

/**
 * The planner's endpoints through the shared bearer-token client (#60):
 * `POST /planned_routes/preview`, `POST /planned_routes`, `PATCH` and `GET
 * /planned_routes/:id`, `POST /planned_routes/:id/copy`, and the multipart
 * `POST /planned_routes/import_gpx`.
 * Every failure comes back as a `Failure` result carrying the envelope's code
 * and French message; only coroutine cancellation throws.
 */
class PlannerApi(private val client: OkHttpClient, private val baseUrl: HttpUrl) : PreviewSource, RouteStore {
    override suspend fun preview(sport: String, waypoints: List<Coord>): PreviewResult {
        val body = buildJsonObject {
            put("sport", sport)
            put("waypoints", JsonArray(waypoints.map { JsonArray(listOf(JsonPrimitive(it.lng), JsonPrimitive(it.lat))) }))
        }
        val request = Request.Builder()
            .url(baseUrl.resolve("/planned_routes/preview")!!)
            .header("Accept", "application/json")
            .post(body.toString().toRequestBody(JSON))
            .build()
        return try {
            withContext(Dispatchers.IO) {
                client.newCall(request).await().use { response -> decode(response.code, response.body.string()) }
            }
        } catch (_: IOException) {
            PreviewResult.Failure(CODE_NETWORK, "Impossible de joindre le serveur.")
        }
    }

    override suspend fun create(draft: RouteDraft): SaveResult =
        send(request("/planned_routes").post(saveBody(draft).toRequestBody(JSON)).build()) { status, text ->
            decodeSaved(status, text)
        }

    override suspend fun update(id: Long, draft: RouteDraft): SaveResult =
        send(request("/planned_routes/$id").patch(saveBody(draft).toRequestBody(JSON)).build()) { status, text ->
            decodeSaved(status, text)
        }

    override suspend fun copy(id: Long, draft: RouteDraft): SaveResult =
        send(request("/planned_routes/$id/copy").post(saveBody(draft).toRequestBody(JSON)).build()) { status, text ->
            decodeSaved(status, text)
        }

    override suspend fun load(id: Long): LoadResult =
        send(request("/planned_routes/$id.json").get().build()) { status, text -> decodeStored(status, text) }

    override suspend fun importGpx(filename: String, bytes: ByteArray): ImportResult {
        val body = MultipartBody.Builder()
            .setType(MultipartBody.FORM)
            .addFormDataPart("gpx_source", filename, bytes.toRequestBody(GPX))
            .build()
        return send(request("/planned_routes/import_gpx").post(body).build()) { status, text -> decodeImport(status, text) }
    }

    private fun request(path: String) =
        Request.Builder().url(baseUrl.resolve(path)!!).header("Accept", "application/json")

    private suspend fun <T> send(request: Request, decode: (Int, String) -> T): T = try {
        withContext(Dispatchers.IO) {
            client.newCall(request).await().use { response -> decode(response.code, response.body.string()) }
        }
    } catch (_: IOException) {
        decode(NETWORK_STATUS, "")
    }

    companion object {
        const val CODE_NETWORK = "network"
        private const val NETWORK_STATUS = 0
        private val GPX = "application/gpx+xml".toMediaType()
        private val JSON = "application/json".toMediaType()
        private val parser = Json { ignoreUnknownKeys = true }

        /** Decodes a preview response: the success body, or the error envelope. */
        fun decode(status: Int, text: String): PreviewResult {
            val json = parse(text)
            if (status in 200..299 && json != null) {
                runCatching { route(json) }.getOrNull()?.let { return PreviewResult.Success(it) }
            }
            val (code, message) = error(status, json, "Le tracé n’a pas pu être calculé.")
            return PreviewResult.Failure(code, message)
        }

        /** The envelope's `code` and French `message`, or a generic pair for a network or non-envelope failure. */
        private fun error(status: Int, json: JsonObject?, fallback: String): Pair<String, String> {
            if (status == NETWORK_STATUS) return CODE_NETWORK to "Impossible de joindre le serveur."
            val error = json?.get("error") as? JsonObject
            return (error?.get("code")?.jsonPrimitive?.contentOrNull ?: "http_$status") to
                (error?.get("message")?.jsonPrimitive?.contentOrNull ?: fallback)
        }

        private fun parse(text: String) = runCatching { parser.parseToJsonElement(text).jsonObject }.getOrNull()

        /** The body of a create, update or copy: `{ planned_route: { name, sport, waypoints: [[lng, lat], …] } }`. */
        fun saveBody(draft: RouteDraft): String = buildJsonObject {
            putJsonObject("planned_route") {
                put("name", draft.name)
                put("sport", draft.sport)
                put("waypoints", JsonArray(draft.waypoints.map { JsonArray(listOf(JsonPrimitive(it.lng), JsonPrimitive(it.lat))) }))
            }
        }.toString()

        /** `201`/`200` with the route fields, or the envelope (`validation_failed`, `no_route`, `routing_failed`, …). */
        fun decodeSaved(status: Int, text: String): SaveResult {
            val json = parse(text)
            if (status in 200..299 && json != null) {
                runCatching { json.getValue("id").jsonPrimitive.long }.getOrNull()?.let { return SaveResult.Saved(it) }
            }
            val (code, message) = error(status, json, "Le parcours n’a pas pu être enregistré.")
            return SaveResult.Failure(code, message)
        }

        /** The editor document of `GET /planned_routes/:id.json`. */
        fun decodeStored(status: Int, text: String): LoadResult {
            val json = parse(text)
            if (status in 200..299 && json != null) {
                runCatching {
                    StoredRoute(
                        id = json.getValue("id").jsonPrimitive.long,
                        name = json.getValue("name").jsonPrimitive.content,
                        sport = json.getValue("sport").jsonPrimitive.content,
                        waypoints = json.getValue("waypoints").jsonArray.map(::coord),
                        coordinates = json.getValue("coordinates").jsonArray.map(::coord),
                        distanceMeters = json.getValue("distance_meters").jsonPrimitive.double,
                        elevationGainMeters = json.getValue("elevation_gain_meters").jsonPrimitive.double,
                        elevationSamples = samples(json),
                    )
                }.getOrNull()?.let { return LoadResult.Loaded(it) }
            }
            val (code, message) = error(status, json, "Le parcours n’a pas pu être ouvert.")
            return LoadResult.Failure(code, message)
        }

        /** `{ waypoints: [[lng, lat], …], name }`, or a `gpx_*` envelope. */
        fun decodeImport(status: Int, text: String): ImportResult {
            val json = parse(text)
            if (status in 200..299 && json != null) {
                runCatching {
                    ImportResult.Imported(
                        waypoints = json.getValue("waypoints").jsonArray.map(::coord),
                        name = (json["name"] as? JsonPrimitive)?.contentOrNull,
                    )
                }.getOrNull()?.let { return it }
            }
            val (code, message) = error(status, json, "Le fichier GPX n’a pas pu être importé.")
            return ImportResult.Failure(code, message)
        }

        private fun samples(json: JsonObject) = json["elevation_samples"]?.jsonArray.orEmpty().map {
            it.jsonArray[0].jsonPrimitive.double to it.jsonArray[1].jsonPrimitive.double
        }

        private fun route(json: JsonObject) = PreviewRoute(
            coordinates = json.getValue("coordinates").jsonArray.map(::coord),
            distanceMeters = json.getValue("distance_meters").jsonPrimitive.double,
            elevationGainMeters = json.getValue("elevation_gain_meters").jsonPrimitive.double,
            elevationSamples = samples(json),
        )

        private fun coord(e: JsonElement) = Coord(e.jsonArray[0].jsonPrimitive.double, e.jsonArray[1].jsonPrimitive.double)
    }
}

private suspend fun Call.await(): Response = suspendCancellableCoroutine { cont ->
    cont.invokeOnCancellation { cancel() }
    enqueue(object : Callback {
        override fun onResponse(call: Call, response: Response) = cont.resume(response)
        override fun onFailure(call: Call, e: IOException) {
            if (!cont.isCancelled) cont.resumeWith(Result.failure(e))
        }
    })
}
