package `in`.earnflow.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

@Serializable
data class UserProfile(
    val id: String,
    val email: String? = null,
    val username: String? = null,
    val role: String = "user",
    val status: String = "active",
    @SerialName("trc20_address") val trc20Address: String? = null,
    @SerialName("player_type") val playerType: String? = "normal",
    @SerialName("vip_status") val vipStatus: String? = "inactive",
    @SerialName("vip_plan_id") val vipPlanId: String? = null,
    @SerialName("vip_activated_at") val vipActivatedAt: String? = null,
    @SerialName("vip_expires_at") val vipExpiresAt: String? = null,
    @SerialName("username_chosen") val usernameChosen: Boolean = false,
    @SerialName("username_change_count") val usernameChangeCount: Int = 0,
    @SerialName("referral_code") val referralCode: String? = null,
    @SerialName("vip_xp") val vipXp: Long = 0L,
    @SerialName("vip_tier") val vipTier: String? = null,
    @SerialName("created_at") val createdAt: String? = null
) {
    val isAdminRole: Boolean
        get() = role.equals("admin", ignoreCase = true) || role.equals("super_admin", ignoreCase = true)

    val isSuperAdminRole: Boolean
        get() = role.equals("super_admin", ignoreCase = true)

    val isEffectiveVip: Boolean
        get() {
            if (!vipStatus.equals("active", ignoreCase = true)) return false
            val exp = vipExpiresAt ?: return playerType.equals("vip", ignoreCase = true)
            return try {
                java.time.Instant.parse(exp).toEpochMilli() > System.currentTimeMillis()
            } catch (_: Exception) {
                true
            }
        }
}

@Serializable
data class LotteryEvent(
    val id: String,
    val title: String = "Four-Digit Lottery",
    val badge: String? = "LIVE",
    @SerialName("ticket_price") val ticketPrice: Double = 10.0,
    @SerialName("pool_prize") val poolPrize: Double = 0.0,
    @SerialName("draw_time") val drawTime: Long? = null,
    val status: String = "active",
    @SerialName("winning_digits") val winningDigits: String? = null,
    @SerialName("draw_result_codes") val drawResultCodes: List<String>? = null,
    @SerialName("participants_count") val participantsCount: Int = 0,
    @SerialName("tickets_sold") val ticketsSold: Int = 0,
    @SerialName("sha256_seed") val sha256Seed: String? = null,
    @SerialName("revealed_seed") val revealedSeed: String? = null,
    @SerialName("room_name") val roomName: String? = null,
    val description: String? = null,
    val currency: String = "USDT",
    @SerialName("start_time") val startTime: Long? = null,
    @SerialName("jackpot_mode") val jackpotMode: String? = "fixed",
    @SerialName("min_jackpot") val minJackpot: Double? = null,
    @SerialName("max_jackpot") val maxJackpot: Double? = null,
    @SerialName("max_total_tickets") val maxTotalTickets: Int? = null,
    @SerialName("max_tickets_per_user") val maxTicketsPerUser: Int? = null,
    @SerialName("draw_mode") val drawMode: String? = "random",
    @SerialName("winner_mode") val winnerMode: String? = "single",
    @SerialName("winner_count") val winnerCount: Int = 1,
    @SerialName("event_category") val eventCategory: String? = "normal",
    @SerialName("is_paused") val isPaused: Boolean = false,
    @SerialName("pause_reason") val pauseReason: String? = null,
    @SerialName("is_deleted") val isDeleted: Boolean = false,
    @SerialName("finalized_at") val finalizedAt: String? = null,
    @SerialName("draw_executed_at") val drawExecutedAt: String? = null,
    @SerialName("scheduled_publish_at") val scheduledPublishAt: String? = null,
    @SerialName("is_published") val isPublished: Boolean = true,
    @SerialName("created_at") val createdAt: String? = null
) {
    val isVipOnly: Boolean
        get() = eventCategory.equals("vip", ignoreCase = true)

    val isFinalized: Boolean
        get() = !finalizedAt.isNullOrBlank() || status.equals("completed", ignoreCase = true)

    val resolvedWinningCodes: List<String>
        get() {
            val list = drawResultCodes?.filter { it.isNotBlank() }.orEmpty()
            if (list.isNotEmpty()) return list
            return if (!winningDigits.isNullOrBlank()) listOf(winningDigits) else emptyList()
        }
}

@Serializable
data class LotteryTicket(
    val id: String,
    @SerialName("event_id") val eventId: String,
    @SerialName("event_title") val eventTitle: String? = null,
    @SerialName("ticket_number") val ticketNumber: String,
    val price: Double = 0.0,
    @SerialName("purchase_time") val purchaseTime: Long? = null,
    val status: String = "active",
    @SerialName("match_tier") val matchTier: String? = null,
    @SerialName("won_amount") val wonAmount: Double = 0.0,
    val claimed: Boolean = false,
    val currency: String = "USDT",
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class LotteryWallet(
    val address: String = "",
    val balance: Double = 0.0,
    @SerialName("lifetime_won") val lifetimeWon: Double = 0.0,
    val network: String = "TRC-20",
    @SerialName("user_id") val userId: String? = null,
    @SerialName("updated_at") val updatedAt: String? = null
)

@Serializable
data class WalletLedgerEntry(
    val id: String,
    @SerialName("transaction_type") val transactionType: String,
    val amount: Double = 0.0,
    @SerialName("balance_before") val balanceBefore: Double? = null,
    @SerialName("balance_after") val balanceAfter: Double? = null,
    val currency: String = "USDT",
    @SerialName("reference_id") val referenceId: String? = null,
    val description: String? = null,
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class DepositOrder(
    val id: String,
    val amount: Double = 0.0,
    val currency: String = "USDT",
    val network: String = "TRC-20",
    val status: String = "waiting",
    @SerialName("invoice_url") val invoiceUrl: String? = null,
    @SerialName("pay_address") val payAddress: String? = null,
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class WithdrawalRequest(
    val id: String,
    @SerialName("user_id") val userId: String? = null,
    @SerialName("user_address") val userAddress: String? = null,
    val amount: Double = 0.0,
    @SerialName("net_disbursal") val netDisbursal: Double? = null,
    @SerialName("network_fee") val networkFee: Double? = null,
    val network: String = "TRC-20",
    @SerialName("destination_address") val destinationAddress: String = "",
    @SerialName("requested_at") val requestedAt: Long? = null,
    val status: String = "pending",
    @SerialName("tx_hash") val txHash: String? = null,
    @SerialName("admin_notes") val adminNotes: String? = null,
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class WinnerPayout(
    val id: String,
    @SerialName("event_id") val eventId: String? = null,
    @SerialName("event_title") val eventTitle: String? = null,
    @SerialName("winner_username") val winnerUsername: String? = null,
    @SerialName("winner_address") val winnerAddress: String? = null,
    @SerialName("winning_digits") val winningDigits: String? = null,
    @SerialName("payout_amount") val payoutAmount: Double = 0.0,
    val status: String = "completed",
    val position: Int? = null,
    @SerialName("payout_type") val payoutType: String? = null,
    @SerialName("tx_hash") val txHash: String? = null,
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class SupportTicket(
    val id: String,
    @SerialName("user_id") val userId: String? = null,
    val name: String? = null,
    val username: String? = null,
    val email: String? = null,
    val subject: String = "",
    val message: String = "",
    val status: String = "pending",
    @SerialName("admin_reply") val adminReply: String? = null,
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class UserNotification(
    val id: String,
    val title: String = "",
    val message: String = "",
    val type: String = "info",
    val category: String? = null,
    @SerialName("thread_id") val threadId: String? = null,
    @SerialName("link_url") val linkUrl: String? = null,
    @SerialName("action_url") val actionUrl: String? = null,
    @SerialName("is_read") val isRead: Boolean = false,
    @SerialName("is_cleared") val isCleared: Boolean = false,
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class ReferralEntry(
    val id: String,
    @SerialName("referred_user_id") val referredUserId: String? = null,
    @SerialName("referred_username") val referredUsername: String? = null,
    val status: String = "active",
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class ReferralRewardEntry(
    val id: String,
    val amount: Double = 0.0,
    @SerialName("reward_type") val rewardType: String = "commission",
    val description: String? = null,
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class LeaderboardEntry(
    val username: String? = null,
    @SerialName("user_id") val userId: String? = null,
    @SerialName("total_wins") val totalWins: Int = 0,
    @SerialName("total_tickets") val totalTickets: Int = 0,
    @SerialName("win_rate") val winRate: Double = 0.0,
    @SerialName("total_won") val totalWon: Double = 0.0,
    @SerialName("player_type") val playerType: String? = null
)

@Serializable
data class DailyRewardStatus(
    val canClaim: Boolean = false,
    val streakDay: Int = 1,
    val secondsRemaining: Long = 0,
    val nextRewardAmount: Double = 0.10,
    val lastClaimedAt: String? = null
)

@Serializable
data class AdminUserSummary(
    val id: String,
    val email: String? = null,
    val username: String? = null,
    val role: String = "user",
    val status: String = "active",
    @SerialName("trc20_address") val trc20Address: String? = null,
    @SerialName("player_type") val playerType: String? = "normal",
    @SerialName("vip_status") val vipStatus: String? = "inactive",
    @SerialName("vip_source") val vipSource: String? = null,
    @SerialName("vip_paid_amount") val vipPaidAmount: Double? = null,
    @SerialName("wallet_balance") val walletBalance: Double = 0.0,
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class AdminBroadcast(
    val id: String,
    val title: String = "",
    val message: String = "",
    @SerialName("broadcast_type") val broadcastType: String = "normal",
    @SerialName("target_audience") val targetAudience: String = "all",
    val status: String = "draft",
    @SerialName("link_url") val linkUrl: String? = null,
    @SerialName("sent_at") val sentAt: String? = null,
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class PlatformSettingRow(
    val key: String,
    val value: JsonElement? = null,
    @SerialName("updated_at") val updatedAt: String? = null
)

@Serializable
data class OtpGatewayResponse(
    val success: Boolean = false,
    val blocked: Boolean = false,
    val reasonCode: String? = null,
    val retryAfterSeconds: Int = 0,
    val cooldownSeconds: Int = 60,
    val error: String? = null,
    val data: JsonObject? = null
)

data class VipPlanOption(
    val id: String,
    val label: String,
    val months: Int,
    val priceUsdt: Double,
    val discountPercent: Int = 0
)
