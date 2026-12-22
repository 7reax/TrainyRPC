import app.trainy.client.AuthClient
import io.ktor.client.plugins.auth.providers.BearerTokens
import java.io.File
import java.nio.file.Files
import java.nio.file.attribute.PosixFilePermissions

class TrainyAuth private constructor(private var refreshToken: String, private val tokenFile: File) {
    suspend fun tokens(): BearerTokens {
        val response = AuthClient.refreshToken(refreshToken)
        save(response.refreshToken)
        return BearerTokens(response.accessToken, response.refreshToken)
    }

    fun save(refreshToken: String) {
        this.refreshToken = refreshToken
        tokenFile.writeText(refreshToken)
        try {
            Files.setPosixFilePermissions(tokenFile.toPath(), PosixFilePermissions.fromString("rw-------"))
        } catch (_: UnsupportedOperationException) {
        }
    }

    companion object {
        fun load(): TrainyAuth {
            val tokenFile = File(System.getProperty("user.home"), ".trainy-rich-presence")
            val refreshToken = if (tokenFile.exists()) {
                tokenFile.readLines().last()
            } else {
                System.getenv("TRAINY_REFRESH_TOKEN") ?: promptHidden("Trainy refresh token: ")
            }

            return TrainyAuth(refreshToken, tokenFile)
        }

        private fun promptHidden(label: String): String {
            val input = System.console()?.readPassword(label)?.concatToString()
                ?: run { print(label); readln() }
            return input.trim()
        }
    }
}
