package `in`.earnflow.core.supabase

import `in`.earnflow.core.model.DailyRewardStatus
import `in`.earnflow.core.model.DepositOrder
import `in`.earnflow.core.model.LeaderboardEntry
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.model.LotteryTicket
import `in`.earnflow.core.model.LotteryWallet
import `in`.earnflow.core.model.PlatformSettingRow
import `in`.earnflow.core.model.ReferralEntry
import `in`.earnflow.core.model.ReferralRewardEntry
import `in`.earnflow.core.model.SupportTicket
import `in`.earnflow.core.model.UserNotification
import `in`.earnflow.core.model.WalletLedgerEntry
import `in`.earnflow.core.model.WithdrawalRequest
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.functions.functions
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import io.ktor.client.statement.bodyAsText
import io.ktor.http.Headers
import io.ktor.http.HttpHeaders
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import java.util.UUID

data class RpcActionResult(
    val success: Boolean,
    val message: String,
    val raw: JsonObject? = null
)

class UserLotteryRepository(private val supabase: SupabaseClient) {

    private fun uid(): String? = supabase.auth.currentUserOrNull()?.id

    suspend fun getServerTimeMs(): Long {
        return runCatching {
            supabase.postgrest.rpc("get_server_time_ms").decodeAs<Long>()
        }.getOrElse { System.currentTimeMillis() }
    }

    suspend fun fetchPublicEvents(): Result<List<LotteryEvent>> = runCatching {
        supabase.postgrest.from("lottery_events")
            .select(
                Columns.list(
                    "id", "title", "badge", "ticket_price", "pool_prize", "draw_time",
                    "status", "winning_digits", "draw_result_codes", "participants_count",
                    "tickets_sold", "sha256_seed", "revealed_seed", "room_name", "description",
                    "currency", "start_time", "jackpot_mode", "min_jackpot", "max_jackpot",
                    "max_total_tickets", "max_tickets_per_user", "draw_mode", "winner_mode",
                    "winner_count", "event_category", "is_paused", "pause_reason",
                    "is_deleted", "finalized_at", "scheduled_publish_at", "is_published", "created_at"
                )
            ) {
                filter { eq("is_deleted", false) }
                order("created_at", Order.DESCENDING)
            }
            .decodeList<LotteryEvent>()
    }

    suspend fun fetchTakenTicketNumbers(eventId: String): List<String> {
        return runCatching {
            supabase.postgrest.rpc(
                "get_taken_ticket_numbers",
                buildJsonObject { put("p_event_id", eventId) }
            ).decodeAs<List<String>>()
        }.getOrDefault(emptyList())
    }

    suspend fun buyTickets(
        eventId: String,
        ticketNumbers: List<String>,
        walletAddress: String,
        username: String
    ): RpcActionResult {
        return runCatching {
            val res = supabase.postgrest.rpc(
                "buy_lottery_tickets_secure",
                buildJsonObject {
                    put("p_event_id", eventId)
                    put("p_ticket_numbers", buildJsonArray { ticketNumbers.forEach { add(kotlinx.serialization.json.JsonPrimitive(it)) } })
                    put("p_user_address", walletAddress)
                    put("p_username", username)
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val msg = res["error"]?.jsonPrimitive?.content
                ?: res["message"]?.jsonPrimitive?.content
                ?: if (ok) "Tickets purchased successfully!" else "Ticket purchase failed."
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Ticket purchase failed.")
        }
    }

    suspend fun fetchUserTickets(): Result<List<LotteryTicket>> {
        val currentUid = uid() ?: return Result.success(emptyList())
        return runCatching {
            supabase.postgrest.from("lottery_tickets")
                .select {
                    filter { eq("user_id", currentUid) }
                    order("created_at", Order.DESCENDING)
                }
                .decodeList<LotteryTicket>()
        }
    }

    suspend fun fetchWallet(): Result<LotteryWallet?> {
        val currentUid = uid() ?: return Result.success(null)
        return runCatching {
            supabase.postgrest.from("lottery_wallets")
                .select {
                    filter { eq("user_id", currentUid) }
                }
                .decodeSingleOrNull<LotteryWallet>()
        }
    }

    suspend fun fetchWalletLedger(): Result<List<WalletLedgerEntry>> {
        val currentUid = uid() ?: return Result.success(emptyList())
        return runCatching {
            supabase.postgrest.from("wallet_ledger")
                .select {
                    filter { eq("user_id", currentUid) }
                    order("created_at", Order.DESCENDING)
                    limit(50)
                }
                .decodeList<WalletLedgerEntry>()
        }
    }

    suspend fun fetchDeposits(): Result<List<DepositOrder>> {
        val currentUid = uid() ?: return Result.success(emptyList())
        return runCatching {
            supabase.postgrest.from("lottery_deposits")
                .select {
                    filter { eq("user_id", currentUid) }
                    order("created_at", Order.DESCENDING)
                    limit(25)
                }
                .decodeList<DepositOrder>()
        }
    }

    suspend fun createDepositInvoice(amountUsdt: Double): RpcActionResult {
        return runCatching {
            val res = supabase.functions.invoke(
                function = "payment-api/create-nowpayments-invoice",
                body = buildJsonObject {
                    put("amount", amountUsdt)
                    put("payCurrency", "usdttrc20")
                    put("network", "TRC-20")
                },
                headers = Headers.build {
                    append(HttpHeaders.ContentType, "application/json")
                }
            )
            val parsed = EarnFlowSupabaseClient.json.decodeFromString<JsonObject>(res.bodyAsText())
            val ok = parsed["success"]?.jsonPrimitive?.booleanOrNull == true || parsed["orderId"] != null
            val msg = parsed["error"]?.jsonPrimitive?.content
                ?: if (ok) "Deposit invoice created." else "Unable to create deposit order."
            RpcActionResult(ok, msg, parsed)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Deposit request failed.")
        }
    }

    suspend fun fetchWithdrawals(): Result<List<WithdrawalRequest>> {
        val currentUid = uid() ?: return Result.success(emptyList())
        return runCatching {
            supabase.postgrest.from("lottery_withdrawals")
                .select {
                    filter { eq("user_id", currentUid) }
                    order("created_at", Order.DESCENDING)
                    limit(25)
                }
                .decodeList<WithdrawalRequest>()
        }
    }

    suspend fun requestWithdrawal(amount: Double, destinationAddress: String, walletAddress: String): RpcActionResult {
        return runCatching {
            val res = supabase.postgrest.rpc(
                "request_withdrawal_secure",
                buildJsonObject {
                    put("p_amount", amount)
                    put("p_destination_address", destinationAddress.trim())
                    put("p_user_address", walletAddress)
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val msg = res["error"]?.jsonPrimitive?.content
                ?: if (ok) "Withdrawal queued for 24-hour TRC-20 processing." else "Withdrawal rejected."
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Withdrawal error.")
        }
    }

    suspend fun getDailyRewardStatus(walletAddress: String): DailyRewardStatus {
        val currentUid = uid() ?: return DailyRewardStatus()
        return runCatching {
            val res = supabase.postgrest.rpc(
                "get_daily_reward_status",
                buildJsonObject {
                    put("p_user_address", walletAddress)
                    put("p_user_id", currentUid)
                }
            ).decodeAs<JsonObject>()
            DailyRewardStatus(
                canClaim = res["can_claim"]?.jsonPrimitive?.booleanOrNull ?: false,
                streakDay = res["streak_day"]?.jsonPrimitive?.intOrNull ?: 1,
                secondsRemaining = res["seconds_remaining"]?.jsonPrimitive?.longOrNull ?: 0L,
                nextRewardAmount = res["next_reward_amount"]?.jsonPrimitive?.doubleOrNull ?: 0.10,
                lastClaimedAt = res["last_claimed_at"]?.jsonPrimitive?.content
            )
        }.getOrDefault(DailyRewardStatus())
    }

    suspend fun claimDailyBonus(walletAddress: String): RpcActionResult {
        val currentUid = uid() ?: return RpcActionResult(false, "Please sign in first.")
        return runCatching {
            val res = supabase.postgrest.rpc(
                "claim_daily_bonus",
                buildJsonObject {
                    put("p_user_address", walletAddress)
                    put("p_user_id", currentUid)
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val amt = res["reward_amount"]?.jsonPrimitive?.doubleOrNull
            val msg = res["error"]?.jsonPrimitive?.content
                ?: if (ok) "Claimed +${amt ?: 0.0} USDT daily bonus!" else "Daily bonus not ready yet."
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Daily bonus claim failed.")
        }
    }

    suspend fun spinLuckyWheel(walletAddress: String): RpcActionResult {
        val currentUid = uid() ?: return RpcActionResult(false, "Please sign in first.")
        return runCatching {
            val res = supabase.postgrest.rpc(
                "spin_lucky_wheel",
                buildJsonObject {
                    put("p_user_address", walletAddress)
                    put("p_user_id", currentUid)
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val prize = res["prize_amount"]?.jsonPrimitive?.doubleOrNull
            val msg = res["error"]?.jsonPrimitive?.content
                ?: if (ok) "Lucky Wheel won +${prize ?: 0.0} USDT!" else "Spin wheel on cooldown."
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Spin wheel failed.")
        }
    }

    suspend fun purchaseVipMembership(planId: String, walletAddress: String): RpcActionResult {
        return runCatching {
            val res = supabase.postgrest.rpc(
                "purchase_vip_membership_secure",
                buildJsonObject {
                    put("p_plan_id", planId)
                    put("p_user_address", walletAddress)
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val msg = res["error"]?.jsonPrimitive?.content
                ?: if (ok) "VIP Membership activated!" else "VIP upgrade failed."
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "VIP upgrade failed.")
        }
    }

    suspend fun fetchLeaderboard(days: Int = 30, limit: Int = 25): List<LeaderboardEntry> {
        return runCatching {
            val res = supabase.postgrest.rpc(
                "get_leaderboard_rankings",
                buildJsonObject {
                    put("p_days", days)
                    put("p_limit", limit)
                }
            ).decodeAs<JsonArray>()
            res.mapNotNull { el ->
                runCatching { EarnFlowSupabaseClient.json.decodeFromJsonElement(LeaderboardEntry.serializer(), el) }.getOrNull()
            }
        }.getOrDefault(emptyList())
    }

    suspend fun fetchNotifications(walletAddress: String): List<UserNotification> {
        val currentUid = uid() ?: return emptyList()
        return runCatching {
            supabase.postgrest.rpc(
                "get_user_notifications",
                buildJsonObject {
                    put("p_user_address", walletAddress)
                    put("p_user_id", currentUid)
                }
            ).decodeAs<List<UserNotification>>()
        }.getOrDefault(emptyList())
    }

    suspend fun markNotificationRead(notificationId: String, walletAddress: String) {
        val currentUid = uid() ?: return
        runCatching {
            supabase.postgrest.rpc(
                "mark_notification_read",
                buildJsonObject {
                    put("p_notification_id", notificationId)
                    put("p_user_address", walletAddress)
                    put("p_user_id", currentUid)
                }
            )
        }
    }

    suspend fun markAllNotificationsRead(walletAddress: String) {
        val currentUid = uid() ?: return
        runCatching {
            supabase.postgrest.rpc(
                "mark_all_notifications_read",
                buildJsonObject {
                    put("p_user_address", walletAddress)
                    put("p_user_id", currentUid)
                }
            )
        }
    }

    suspend fun fetchReferrals(): List<ReferralEntry> {
        val currentUid = uid() ?: return emptyList()
        return runCatching {
            supabase.postgrest.from("user_referrals")
                .select {
                    filter { eq("referrer_id", currentUid) }
                    order("created_at", Order.DESCENDING)
                }
                .decodeList<ReferralEntry>()
        }.getOrDefault(emptyList())
    }

    suspend fun fetchReferralRewards(): List<ReferralRewardEntry> {
        val currentUid = uid() ?: return emptyList()
        return runCatching {
            supabase.postgrest.from("referral_rewards")
                .select {
                    filter { eq("referrer_id", currentUid) }
                    order("created_at", Order.DESCENDING)
                }
                .decodeList<ReferralRewardEntry>()
        }.getOrDefault(emptyList())
    }

    suspend fun checkDepositStatus(depositId: String): RpcActionResult {
        return runCatching {
            val res = supabase.functions.invoke(
                function = "payment-api/check-deposit-status",
                body = buildJsonObject { put("depositId", depositId) },
                headers = Headers.build { append(HttpHeaders.ContentType, "application/json") }
            )
            val parsed = EarnFlowSupabaseClient.json.decodeFromString<JsonObject>(res.bodyAsText())
            val status = parsed["status"]?.jsonPrimitive?.content ?: "waiting"
            RpcActionResult(true, status, parsed)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Unable to check status.")
        }
    }

    suspend fun fetchSupportTickets(): List<SupportTicket> {
        val currentUid = uid() ?: return emptyList()
        return runCatching {
            supabase.postgrest.from("support_tickets")
                .select {
                    filter { eq("user_id", currentUid) }
                    order("created_at", Order.DESCENDING)
                }
                .decodeList<SupportTicket>()
        }.getOrDefault(emptyList())
    }

    suspend fun submitSupportTicket(
        name: String,
        username: String,
        email: String,
        subject: String,
        message: String,
        walletAddress: String
    ): RpcActionResult {
        val currentUid = uid() ?: return RpcActionResult(false, "Please log in to submit a support inquiry.")
        val ticketId = "tkt-${System.currentTimeMillis().toString(36)}-${UUID.randomUUID().toString().take(4)}"
        return runCatching {
            supabase.postgrest.from("support_tickets").insert(
                buildJsonObject {
                    put("id", ticketId)
                    put("user_id", currentUid)
                    if (walletAddress.isNotBlank()) put("user_address", walletAddress)
                    put("name", name.trim())
                    put("username", username.trim())
                    put("email", email.trim().lowercase())
                    put("subject", subject.trim().ifBlank { "General Inquiry" })
                    put("message", message.trim())
                    put("status", "pending")
                }
            )
            RpcActionResult(true, "Support ticket #$ticketId submitted!")
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Failed to submit ticket.")
        }
    }

    suspend fun fetchPlatformSettings(): List<PlatformSettingRow> {
        return runCatching {
            supabase.postgrest.from("platform_settings")
                .select()
                .decodeList<PlatformSettingRow>()
        }.getOrDefault(emptyList())
    }
}
