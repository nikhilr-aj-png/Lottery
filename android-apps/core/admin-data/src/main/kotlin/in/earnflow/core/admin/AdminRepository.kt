package `in`.earnflow.core.admin

import `in`.earnflow.core.model.AdminBroadcast
import `in`.earnflow.core.model.AdminUserSummary
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.model.PlatformSettingRow
import `in`.earnflow.core.model.ReferralEntry
import `in`.earnflow.core.model.SupportTicket
import `in`.earnflow.core.model.WinnerPayout
import `in`.earnflow.core.model.WithdrawalRequest
import `in`.earnflow.core.supabase.EarnFlowSupabaseClient
import `in`.earnflow.core.supabase.RpcActionResult
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.query.Order
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.util.UUID

class AdminRepository(private val supabase: SupabaseClient) {

    suspend fun fetchAllEventsAdmin(): Result<List<LotteryEvent>> = runCatching {
        supabase.postgrest.from("lottery_events")
            .select {
                filter { eq("is_deleted", false) }
                order("created_at", Order.DESCENDING)
            }
            .decodeList<LotteryEvent>()
    }

    suspend fun createLotteryEvent(
        title: String,
        ticketPrice: Double,
        poolPrize: Double,
        durationMinutes: Int,
        category: String = "normal",
        drawMode: String = "random",
        winnerCount: Int = 1,
        presetDigits: String? = null
    ): RpcActionResult {
        val nowMs = System.currentTimeMillis()
        val drawMs = nowMs + durationMinutes.coerceAtLeast(1) * 60_000L
        val eventId = "evt_${nowMs}_${UUID.randomUUID().toString().take(6)}"
        val digits = presetDigits?.filter { it.isDigit() }?.takeIf { it.length == 4 }
        return runCatching {
            val res = supabase.postgrest.rpc(
                "create_provably_fair_lottery_round",
                buildJsonObject {
                    put("p_id", eventId)
                    put("p_title", title.trim())
                    put("p_badge", if (category == "vip") "VIP POOL" else "LIVE")
                    put("p_ticket_price", ticketPrice)
                    put("p_pool_prize", poolPrize)
                    put("p_draw_time", drawMs)
                    put(
                        "p_block_target",
                        buildJsonObject {
                            put("event_category", category)
                            put("draw_mode", drawMode)
                            put("winner_count", winnerCount.coerceAtLeast(1))
                        }.toString()
                    )
                    put("p_theme", "gold")
                    put("p_banner_image", "/items/Four Digit Lottery.jpg")
                    put("p_min_prize", poolPrize)
                    put("p_max_prize", poolPrize)
                    put("p_winner_share_percent", 100)
                    put("p_winner_count", winnerCount.coerceAtLeast(1))
                    if (digits != null) {
                        put("p_target_winning_digits", digits)
                    } else {
                        put("p_target_winning_digits", kotlinx.serialization.json.JsonNull)
                    }
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: true
            val msg = res["error"]?.jsonPrimitive?.content ?: "Lottery pool deployed!"
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Failed to create lottery event.")
        }
    }

    suspend fun saveWinningDigits(
        eventId: String,
        codes: List<String>,
        winnerMode: String = if (codes.size > 1) "multiple" else "single",
        drawMode: String = "preset"
    ): RpcActionResult {
        val cleanCodes = codes.mapNotNull {
            val d = it.filter(Char::isDigit)
            if (d.length == 4) d else null
        }.distinct()
        return runCatching {
            val res = supabase.postgrest.rpc(
                "admin_save_event_winning_digits_secure",
                buildJsonObject {
                    put("p_event_id", eventId)
                    put("p_winning_codes", buildJsonArray { cleanCodes.forEach { add(JsonPrimitive(it)) } })
                    put("p_winner_mode", winnerMode)
                    put("p_draw_mode", drawMode)
                    put("p_payout_share_percent", 100)
                    put(
                        "p_winner_distribution",
                        buildJsonArray {
                            add(buildJsonObject {
                                put("position", 1)
                                put("percent", 100)
                            })
                        }
                    )
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val msg = res["error"]?.jsonPrimitive?.content ?: if (ok) "Winning digits saved!" else "Failed to save digits."
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Failed to save winning digits.")
        }
    }

    suspend fun setEventPaused(eventId: String, isPaused: Boolean, reason: String = "Administrative hold"): RpcActionResult {
        return runCatching {
            val res = supabase.postgrest.rpc(
                "admin_set_event_pause_secure",
                buildJsonObject {
                    put("p_event_id", eventId)
                    put("p_is_paused", isPaused)
                    put("p_reason", reason)
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val msg = res["error"]?.jsonPrimitive?.content ?: if (ok) {
                if (isPaused) "Event paused." else "Event resumed."
            } else {
                "Failed to update pause status."
            }
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Pause update failed.")
        }
    }

    suspend fun executeDraw(eventId: String, customDigits: String? = null, winnerCount: Int = 1): RpcActionResult {
        val clean = customDigits?.filter(Char::isDigit)?.takeIf { it.isNotEmpty() }?.padStart(4, '0')?.takeLast(4)
        return runCatching {
            val res = supabase.postgrest.rpc(
                "finalize_lottery_draw_secure",
                buildJsonObject {
                    put("p_event_id", eventId)
                    if (clean != null) {
                        put("p_winning_codes", buildJsonArray { add(JsonPrimitive(clean)) })
                        put("p_custom_digits", clean)
                        put("p_draw_mode", "preset")
                    } else {
                        put("p_winning_codes", kotlinx.serialization.json.JsonNull)
                        put("p_custom_digits", kotlinx.serialization.json.JsonNull)
                        put("p_draw_mode", kotlinx.serialization.json.JsonNull)
                    }
                    put("p_custom_winner_count", winnerCount.coerceAtLeast(1))
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val winning = res["winning_digits"]?.jsonPrimitive?.content
            val msg = res["error"]?.jsonPrimitive?.content
                ?: if (ok) "Draw finalized! Winning code: ${winning ?: "Published"}" else "Draw finalization failed."
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Draw finalization failed.")
        }
    }

    suspend fun deleteOrArchiveEvent(eventId: String, forceCancel: Boolean = false, reason: String = "Archived by admin"): RpcActionResult {
        return runCatching {
            val res = supabase.postgrest.rpc(
                "admin_delete_event_secure",
                buildJsonObject {
                    put("p_event_id", eventId)
                    put("p_force_cancel", forceCancel)
                    put("p_reason", reason)
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val msg = res["error"]?.jsonPrimitive?.content ?: if (ok) "Event archived." else "Could not delete event."
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Delete event failed.")
        }
    }

    suspend fun fetchAllWithdrawals(): Result<List<WithdrawalRequest>> = runCatching {
        supabase.postgrest.from("lottery_withdrawals")
            .select {
                order("created_at", Order.DESCENDING)
                limit(100)
            }
            .decodeList<WithdrawalRequest>()
    }

    suspend fun processWithdrawal(orderId: String, action: String, txHash: String? = null, notes: String? = null): RpcActionResult {
        return runCatching {
            val res = supabase.postgrest.rpc(
                "admin_process_withdrawal_secure",
                buildJsonObject {
                    put("p_order_id", orderId)
                    put("p_action", action)
                    if (!txHash.isNullOrBlank()) put("p_tx_hash", txHash.trim())
                    if (!notes.isNullOrBlank()) put("p_notes", notes.trim())
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val msg = res["error"]?.jsonPrimitive?.content
                ?: if (ok) "Withdrawal ${action}d successfully!" else "Withdrawal action failed."
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Withdrawal processing error.")
        }
    }

    suspend fun fetchWinnerPayouts(): Result<List<WinnerPayout>> = runCatching {
        supabase.postgrest.from("winner_payouts")
            .select {
                order("created_at", Order.DESCENDING)
                limit(100)
            }
            .decodeList<WinnerPayout>()
    }

    suspend fun fetchAllUsers(): Result<List<AdminUserSummary>> = runCatching {
        val res = supabase.postgrest.rpc("admin_get_users_with_wallets").decodeAs<JsonObject>()
        val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
        if (ok && res["users"] is JsonArray) {
            (res["users"] as JsonArray).mapNotNull { el ->
                runCatching { EarnFlowSupabaseClient.json.decodeFromJsonElement(AdminUserSummary.serializer(), el) }.getOrNull()
            }
        } else {
            emptyList()
        }
    }

    suspend fun adjustUserWallet(
        targetUserId: String,
        action: String,
        amount: Double,
        reason: String
    ): RpcActionResult {
        val idemKey = "adm-adj-$targetUserId-${System.currentTimeMillis()}"
        return runCatching {
            val res = supabase.postgrest.rpc(
                "admin_adjust_user_wallet_secure",
                buildJsonObject {
                    put("p_target_user_id", targetUserId)
                    put("p_action", action)
                    put("p_amount", amount)
                    put("p_reason", reason.trim().ifBlank { "admin_balance_adjustment" })
                    put("p_idempotency_key", idemKey)
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val msg = res["error"]?.jsonPrimitive?.content ?: if (ok) "Wallet updated!" else "Adjustment failed."
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Wallet adjustment error.")
        }
    }

    suspend fun updateUserCategory(targetUserId: String, playerType: String, reason: String): RpcActionResult {
        return runCatching {
            val res = supabase.postgrest.rpc(
                "admin_update_user_player_category_secure",
                buildJsonObject {
                    put("p_target_user_id", targetUserId)
                    put("p_player_type", playerType)
                    put("p_reason", reason.ifBlank { "Admin category update" })
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: false
            val msg = res["error"]?.jsonPrimitive?.content ?: if (ok) "Category updated to $playerType!" else "Update failed."
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Category update failed.")
        }
    }

    suspend fun toggleUserStatus(userId: String, currentStatus: String): RpcActionResult {
        val next = if (currentStatus.equals("blocked", ignoreCase = true)) "active" else "blocked"
        return runCatching {
            supabase.postgrest.from("profiles").update(
                buildJsonObject { put("status", next) }
            ) {
                filter { eq("id", userId) }
            }
            RpcActionResult(true, "User status set to ${next.uppercase()}.")
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Failed to update status.")
        }
    }

    suspend fun updateUserRole(userId: String, newRole: String): RpcActionResult {
        return runCatching {
            supabase.postgrest.from("profiles").update(
                buildJsonObject { put("role", newRole) }
            ) {
                filter { eq("id", userId) }
            }
            RpcActionResult(true, "Role updated to $newRole.")
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Only Super Admins can modify account roles.")
        }
    }

    suspend fun fetchAllSupportTickets(): Result<List<SupportTicket>> = runCatching {
        supabase.postgrest.from("support_tickets")
            .select {
                order("created_at", Order.DESCENDING)
                limit(100)
            }
            .decodeList<SupportTicket>()
    }

    suspend fun replySupportTicket(ticketId: String, status: String, reply: String?): RpcActionResult {
        return runCatching {
            supabase.postgrest.from("support_tickets").update(
                buildJsonObject {
                    put("status", status)
                    if (!reply.isNullOrBlank()) put("admin_reply", reply.trim())
                }
            ) {
                filter { eq("id", ticketId) }
            }
            RpcActionResult(true, "Ticket updated to ${status.uppercase()}.")
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Failed to update ticket.")
        }
    }

    suspend fun fetchBroadcasts(): Result<List<AdminBroadcast>> = runCatching {
        val res = supabase.postgrest.rpc("admin_get_broadcasts").decodeAs<JsonObject>()
        val arr = (res["broadcasts"] as? JsonArray) ?: return@runCatching emptyList()
        arr.mapNotNull { el ->
            runCatching { EarnFlowSupabaseClient.json.decodeFromJsonElement(AdminBroadcast.serializer(), el) }.getOrNull()
        }
    }

    suspend fun saveAndSendBroadcast(
        title: String,
        message: String,
        broadcastType: String = "normal",
        targetAudience: String = "all"
    ): RpcActionResult {
        return runCatching {
            val saved = supabase.postgrest.rpc(
                "admin_save_broadcast",
                buildJsonObject {
                    put(
                        "p_payload",
                        buildJsonObject {
                            put("title", title.trim())
                            put("message", message.trim())
                            put("broadcast_type", broadcastType)
                            put("target_audience", targetAudience)
                        }
                    )
                }
            ).decodeAs<JsonObject>()
            val broadcastId = saved["id"]?.jsonPrimitive?.content
                ?: (saved["broadcast"] as? JsonObject)?.get("id")?.jsonPrimitive?.content
                ?: return@runCatching RpcActionResult(false, "Broadcast saved without id.")
            supabase.postgrest.rpc(
                "admin_send_broadcast",
                buildJsonObject { put("p_broadcast_id", broadcastId) }
            )
            RpcActionResult(true, "Broadcast sent to players!")
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Failed to send broadcast.")
        }
    }

    suspend fun fetchPlatformSettingsRows(): List<PlatformSettingRow> {
        return runCatching {
            supabase.postgrest.from("platform_settings")
                .select()
                .decodeList<PlatformSettingRow>()
        }.getOrDefault(emptyList())
    }

    suspend fun fetchAllReferralsAdmin(): List<ReferralEntry> {
        return runCatching {
            supabase.postgrest.from("user_referrals")
                .select {
                    order("created_at", Order.DESCENDING)
                    limit(100)
                }
                .decodeList<ReferralEntry>()
        }.getOrDefault(emptyList())
    }

    suspend fun updatePlatformSettings(
        houseFeePercent: Double,
        minWithdrawal: Double,
        maxWithdrawal: Double = 10000.0,
        vipPrice1Month: Double,
        resultsRetentionHours: Double = 1.0
    ): RpcActionResult {
        return runCatching {
            val res = supabase.postgrest.rpc(
                "admin_update_platform_settings_secure",
                buildJsonObject {
                    put(
                        "p_payload",
                        buildJsonObject {
                            put("houseFeePercent", houseFeePercent)
                            put("minWithdrawal", minWithdrawal)
                            put("maxWithdrawal", maxWithdrawal)
                            put("vipMembershipPrice", vipPrice1Month)
                            put("resultsRetentionHours", resultsRetentionHours)
                        }
                    )
                }
            ).decodeAs<JsonObject>()
            val ok = res["success"]?.jsonPrimitive?.booleanOrNull ?: true
            val msg = res["error"]?.jsonPrimitive?.content ?: "Platform settings saved!"
            RpcActionResult(ok, msg, res)
        }.getOrElse { err ->
            RpcActionResult(false, err.message ?: "Failed to save settings.")
        }
    }
}
