import io.ktor.client.HttpClient
import io.github.oshai.kotlinlogging.KotlinLogging
import io.ktor.client.engine.okhttp.OkHttp
import io.ktor.client.request.bearerAuth
import io.ktor.client.request.forms.submitForm
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.http.content.TextContent
import io.ktor.http.isSuccess
import io.ktor.http.parameters
import kotlinx.coroutines.delay
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.io.File
import java.nio.file.Files
import java.nio.file.attribute.PosixFilePermissions
import kotlin.time.Duration.Companion.seconds

private const val API = "https://discord.com/api/v10"
const val DISCORD_APP = "1581778313590997185"

private val logger = KotlinLogging.logger {}

private val http = HttpClient(OkHttp)

internal val json = Json { encodeDefaults = true; explicitNulls = false }

@Serializable
data class Activity(
    val name: String,
    val details: String? = null,
    val state: String? = null,
    val timestamps: Timestamps? = null,
    val assets: Assets? = null,
    val type: Int = 0,
    @SerialName("application_id") val applicationId: String = DISCORD_APP,
    val platform: String = "desktop",
)

@Serializable
data class Timestamps(val start: String? = null, val end: String? = null)

@Serializable
data class Assets(
    @SerialName("large_image") val largeImage: String? = null,
    @SerialName("large_text") val largeText: String? = null,
    @SerialName("small_image") val smallImage: String? = null,
    @SerialName("small_text") val smallText: String? = null,
)

@Serializable
private data class SessionRequest(val activities: List<Activity>? = null, val token: String? = null)

private val tokenFile = File(System.getProperty("user.home"), ".trainy-rich-presence-discord")

class Discord private constructor(
    private var access: String,
    private var refresh: String,
    private val assets: Map<String, String>,
) {
    private var session: String? = null

    suspend fun set(activity: Activity?) {
        if (activity == null && session == null) return
        val body = SessionRequest(activity?.let { listOf(withImageUrls(it)) }, session)
        val response = http.post("$API/users/@me/headless-sessions" + if (activity == null) "/delete" else "") {
            bearerAuth(access)
            setBody(TextContent(json.encodeToString(body), ContentType.Application.Json))
        }

        session = null
        if (response.status == HttpStatusCode.Unauthorized) refresh()
        check(response.status.isSuccess()) { "Discord ${response.status}: ${response.bodyAsText()}" }
        if (activity != null && response.status != HttpStatusCode.NoContent) {
            session = response.json()["token"]?.jsonPrimitive?.contentOrNull
        }
    }

    private fun withImageUrls(activity: Activity): Activity {
        fun url(name: String?) = assets[name]?.let { "https://cdn.discordapp.com/app-assets/$DISCORD_APP/$it.png" } ?: name
        val images = activity.assets ?: return activity
        return activity.copy(assets = images.copy(largeImage = url(images.largeImage), smallImage = url(images.smallImage)))
    }

    private suspend fun refresh() {
        val response = form("token", "grant_type" to "refresh_token", "refresh_token" to refresh)
        check(response["error"] == null) { "Discord token refresh failed: ${response["error"]}" }
        save(response).let { (a, r) -> access = a; refresh = r }
    }

    companion object {
        suspend fun load(): Discord {
            val saved = tokenFile.takeIf { it.exists() }?.readLines()
            val (access, refresh) = if (saved != null && saved.size >= 2) saved[0] to saved[1] else link()
            return Discord(access, refresh, loadAssets()).apply { refresh() }
        }

        private suspend fun loadAssets(): Map<String, String> = try {
            Json.parseToJsonElement(http.get("$API/oauth2/applications/$DISCORD_APP/assets").bodyAsText())
                .jsonArray.associate { it.jsonObject.string("name") to it.jsonObject.string("id") }
        } catch (e: Exception) {
            logger.warn { "Could not load Discord images: ${e.message}" }
            emptyMap()
        }

        private suspend fun link(): Pair<String, String> {
            val auth = form("device/authorize", "scope" to "sdk.social_layer_presence")
            logger.info { "Open ${auth.string("verification_uri")} and enter the code ${auth.string("user_code")} to connect Discord" }

            var wait = auth["interval"]?.jsonPrimitive?.longOrNull ?: 5
            while (true) {
                delay(wait.seconds)
                val response = form(
                    "token",
                    "grant_type" to "urn:ietf:params:oauth:grant-type:device_code",
                    "device_code" to auth.string("device_code"),
                )
                when (val error = response["error"]?.jsonPrimitive?.contentOrNull) {
                    null -> return save(response)
                    "authorization_pending" -> {}
                    "slow_down" -> wait += 5
                    else -> error("Discord login failed: $error")
                }
            }
        }

        private fun save(response: JsonObject): Pair<String, String> {
            val tokens = response.string("access_token") to response.string("refresh_token")
            tokenFile.writeText("${tokens.first}\n${tokens.second}\n")
            try {
                Files.setPosixFilePermissions(tokenFile.toPath(), PosixFilePermissions.fromString("rw-------"))
            } catch (_: UnsupportedOperationException) { }
            return tokens
        }

        private suspend fun form(path: String, vararg fields: Pair<String, String>) =
            http.submitForm("$API/oauth2/$path", parameters {
                append("client_id", DISCORD_APP)
                fields.forEach { (key, value) -> append(key, value) }
            }).json()
    }
}

private suspend fun HttpResponse.json() = Json.parseToJsonElement(bodyAsText()).jsonObject
private fun JsonObject.string(name: String) = this[name]?.jsonPrimitive?.contentOrNull ?: error("Discord response without $name")
