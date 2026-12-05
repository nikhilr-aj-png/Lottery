package `in`.earnflow.core.supabase

import android.content.Context
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.Auth
import io.github.jan.supabase.auth.FlowType
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.functions.Functions
import io.github.jan.supabase.postgrest.Postgrest
import io.github.jan.supabase.realtime.Realtime
import io.ktor.client.engine.okhttp.OkHttp
import kotlinx.serialization.json.Json

object EarnFlowSupabaseClient {
    const val USER_OAUTH_SCHEME = "in.earnflow.user"
    const val USER_OAUTH_HOST = "login-callback"
    const val USER_OAUTH_REDIRECT = "$USER_OAUTH_SCHEME://$USER_OAUTH_HOST"

    val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
        coerceInputValues = true
    }

    fun create(context: Context, appNamespace: String): SupabaseClient {
        return createSupabaseClient(
            supabaseUrl = BuildConfig.SUPABASE_URL,
            supabaseKey = BuildConfig.SUPABASE_ANON_KEY
        ) {
            httpEngine = OkHttp.create()
            install(Auth) {
                sessionManager = EncryptedSessionManager(context, appNamespace)
                autoLoadFromStorage = true
                alwaysAutoRefresh = true
                flowType = FlowType.PKCE
                if (appNamespace == "user") {
                    scheme = USER_OAUTH_SCHEME
                    host = USER_OAUTH_HOST
                    defaultRedirectUrl = USER_OAUTH_REDIRECT
                }
            }
            install(Postgrest)
            install(Realtime)
            install(Functions)
        }
    }
}
