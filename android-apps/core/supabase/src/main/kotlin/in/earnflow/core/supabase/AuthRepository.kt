package `in`.earnflow.core.supabase

import `in`.earnflow.core.model.OtpGatewayResponse
import `in`.earnflow.core.model.UserProfile
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.OtpType
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.providers.Google
import io.github.jan.supabase.auth.providers.builtin.Email
import io.github.jan.supabase.auth.status.SessionStatus
import io.github.jan.supabase.functions.functions
import io.github.jan.supabase.postgrest.postgrest
import io.ktor.client.statement.bodyAsText
import io.ktor.http.Headers
import io.ktor.http.HttpHeaders
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.util.UUID

data class AdminVerificationResult(
    val isAdmin: Boolean,
    val isSuperAdmin: Boolean,
    val profile: UserProfile?
)

data class UsernameAvailabilityResult(
    val valid: Boolean,
    val message: String
)

class AuthRepository(private val supabase: SupabaseClient) {

    val sessionStatus: Flow<SessionStatus>
        get() = supabase.auth.sessionStatus

    fun currentUserId(): String? = supabase.auth.currentUserOrNull()?.id

    fun currentUserEmail(): String? = supabase.auth.currentUserOrNull()?.email

    suspend fun restoreSession() {
        runCatching { supabase.auth.awaitInitialization() }
    }

    suspend fun signInWithEmail(email: String, password: String): Result<UserProfile?> {
        return runCatching {
            supabase.auth.signInWith(Email) {
                this.email = email.trim().lowercase()
                this.password = password
            }
            fetchCurrentProfile().getOrNull()
        }
    }

    suspend fun signInWithGoogle(): Result<Unit> {
        return runCatching {
            supabase.auth.signInWith(
                provider = Google,
                redirectUrl = EarnFlowSupabaseClient.USER_OAUTH_REDIRECT
            )
            Unit
        }
    }

    fun validateOtpEmail(rawEmail: String): Pair<Boolean, String> {
        val clean = rawEmail.trim().lowercase()
        val basicEmail = Regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]{2,}$")
        if (!basicEmail.matches(clean)) return false to "Please enter a valid email address."
        val domain = clean.substringAfter('@')
        if (domain == "earnflow.in" || domain.endsWith(".earnflow.in")) {
            return false to "Platform @earnflow.in emails cannot receive user OTP codes. Use a real inbox like Gmail."
        }
        if (domain.endsWith(".invalid") || domain.endsWith(".local") || domain.endsWith(".test") || domain.endsWith(".example")) {
            return false to "Test/reserved domains cannot receive verification emails."
        }
        return true to clean
    }

    suspend fun signOut() {
        runCatching { supabase.auth.signOut() }
    }

    suspend fun checkUsernameAvailability(rawUsername: String): UsernameAvailabilityResult {
        val clean = rawUsername.trim().replace(Regex("^@\\s*"), "").trim()
        if (clean.isEmpty()) return UsernameAvailabilityResult(false, "User ID is required")
        if (!Regex("^[a-zA-Z0-9_]+$").matches(clean)) {
            return UsernameAvailabilityResult(false, "Only letters, numbers, and underscore (_) are allowed")
        }
        if (clean.length < 3) return UsernameAvailabilityResult(false, "User ID must be at least 3 characters")
        if (clean.length > 20) return UsernameAvailabilityResult(false, "User ID cannot exceed 20 characters")

        return runCatching {
            val res = supabase.postgrest.rpc(
                "check_username_availability",
                buildJsonObject { put("p_username", clean) }
            ).decodeAs<JsonObject>()
            val valid = res["valid"]?.jsonPrimitive?.booleanOrNull
                ?: res["available"]?.jsonPrimitive?.booleanOrNull
                ?: false
            val msg = res["message"]?.jsonPrimitive?.content
                ?: if (valid) "User ID is available!" else "This User ID is already taken."
            UsernameAvailabilityResult(valid, msg)
        }.getOrElse {
            UsernameAvailabilityResult(false, "Unable to verify User ID right now.")
        }
    }

    suspend fun requestSignupOtp(
        email: String,
        password: String,
        username: String
    ): OtpGatewayResponse {
        return invokeOtpGateway(
            action = "signup",
            email = email,
            password = password,
            username = username
        )
    }

    suspend fun resendSignupOtp(email: String): OtpGatewayResponse {
        return invokeOtpGateway(action = "resend_signup", email = email)
    }

    suspend fun requestPasswordResetOtp(email: String): OtpGatewayResponse {
        return invokeOtpGateway(action = "recovery", email = email)
    }

    private suspend fun invokeOtpGateway(
        action: String,
        email: String,
        password: String? = null,
        username: String? = null
    ): OtpGatewayResponse {
        val cleanEmail = email.trim().lowercase()
        val idempotencyKey = "otp_${action}_${cleanEmail.length}_${UUID.randomUUID()}".take(120)
        val body = buildJsonObject {
            put("action", action)
            put("email", cleanEmail)
            if (password != null) put("password", password)
            if (username != null) put("username", username.trim())
            put("idempotencyKey", idempotencyKey)
            put("sourceEnv", "production")
            put("dryRun", false)
            put("clientFingerprint", "android-native")
        }

        return runCatching {
            val response = supabase.functions.invoke(
                function = "auth-otp-gateway",
                body = body,
                headers = Headers.build {
                    append(HttpHeaders.ContentType, "application/json")
                    append("x-idempotency-key", idempotencyKey)
                }
            )
            val text = response.bodyAsText()
            EarnFlowSupabaseClient.json.decodeFromString<OtpGatewayResponse>(text)
        }.getOrElse { err ->
            OtpGatewayResponse(
                success = false,
                retryAfterSeconds = 0,
                error = err.message ?: "Network error contacting verification gateway."
            )
        }
    }

    suspend fun verifySignupOtp(email: String, token: String, username: String): Result<UserProfile?> {
        val cleanEmail = email.trim().lowercase()
        val cleanToken = token.trim()
        return runCatching {
            val firstTry = runCatching {
                supabase.auth.verifyEmailOtp(
                    type = OtpType.Email.SIGNUP,
                    email = cleanEmail,
                    token = cleanToken
                )
            }
            if (firstTry.isFailure) {
                supabase.auth.verifyEmailOtp(
                    type = OtpType.Email.EMAIL,
                    email = cleanEmail,
                    token = cleanToken
                )
            }
            val uid = currentUserId()
            if (uid != null && username.isNotBlank()) {
                runCatching {
                    supabase.postgrest.from("profiles").update(
                        buildJsonObject {
                            put("username", username.trim().replace(Regex("^@\\s*"), ""))
                            put("username_chosen", true)
                        }
                    ) {
                        filter { eq("id", uid) }
                    }
                }
            }
            fetchCurrentProfile().getOrNull()
        }
    }

    suspend fun verifyRecoveryOtpAndResetPassword(
        email: String,
        token: String,
        newPassword: String
    ): Result<Unit> {
        val cleanEmail = email.trim().lowercase()
        return runCatching {
            supabase.auth.verifyEmailOtp(
                type = OtpType.Email.RECOVERY,
                email = cleanEmail,
                token = token.trim()
            )
            supabase.auth.updateUser {
                password = newPassword
            }
            Unit
        }
    }

    suspend fun fetchCurrentProfile(): Result<UserProfile?> {
        val uid = currentUserId() ?: return Result.success(null)
        return runCatching {
            supabase.postgrest.from("profiles")
                .select {
                    filter { eq("id", uid) }
                }
                .decodeSingleOrNull<UserProfile>()
        }
    }

    suspend fun verifyServerAdminAccess(): AdminVerificationResult {
        val uid = currentUserId() ?: return AdminVerificationResult(false, false, null)
        return runCatching {
            val profile = fetchCurrentProfile().getOrNull()
            val isAdm = runCatching {
                supabase.postgrest.rpc("is_admin").decodeAs<Boolean>()
            }.getOrDefault(false)
            val isSup = runCatching {
                supabase.postgrest.rpc("is_super_admin").decodeAs<Boolean>()
            }.getOrDefault(false)

            val role = profile?.role?.lowercase() ?: "user"
            val admAllowed = isAdm && (role == "admin" || role == "super_admin")
            val supAllowed = isSup && role == "super_admin"
            AdminVerificationResult(
                isAdmin = admAllowed,
                isSuperAdmin = supAllowed,
                profile = profile
            )
        }.getOrElse {
            AdminVerificationResult(false, false, null)
        }
    }

    suspend fun updateTrc20Address(address: String): Result<Unit> {
        val uid = currentUserId() ?: return Result.failure(IllegalStateException("Not authenticated"))
        val clean = address.trim()
        if (!clean.startsWith("T") || clean.length != 34) {
            return Result.failure(IllegalArgumentException("Invalid TRC-20 address. Must start with 'T' and be 34 characters."))
        }
        return runCatching {
            supabase.postgrest.from("profiles").update(
                buildJsonObject { put("trc20_address", clean) }
            ) {
                filter { eq("id", uid) }
            }
            Unit
        }
    }

    suspend fun updateUsername(newUsername: String): Result<Unit> {
        val uid = currentUserId() ?: return Result.failure(IllegalStateException("Not authenticated"))
        val clean = newUsername.trim().replace(Regex("^@\\s*"), "")
        return runCatching {
            supabase.postgrest.from("profiles").update(
                buildJsonObject {
                    put("username", clean)
                    put("username_chosen", true)
                }
            ) {
                filter { eq("id", uid) }
            }
            Unit
        }
    }
}
