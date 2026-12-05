package `in`.earnflow.user.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.model.UserNotification
import `in`.earnflow.core.ui.EarnFlowCard
import `in`.earnflow.core.ui.EarnFlowColors
import `in`.earnflow.core.ui.EarnFlowFormatters
import `in`.earnflow.core.ui.GoldActionButton
import `in`.earnflow.core.ui.LocalResponsiveSpec
import `in`.earnflow.core.ui.ResponsiveGrid
import `in`.earnflow.core.ui.StatMetricCard
import `in`.earnflow.core.ui.StatusPill
import `in`.earnflow.user.R
import `in`.earnflow.user.UserUiState
import java.util.Locale
import kotlin.random.Random

@Composable
fun LobbyScreen(
    state: UserUiState,
    contentPadding: PaddingValues,
    onEnterEvent: (LotteryEvent) -> Unit,
    onOpenAuth: () -> Unit,
    onViewResults: () -> Unit = {}
) {
    val spec = LocalResponsiveSpec.current
    val activePools = remember(state.events, state.currentTimeMs) {
        state.events.filter {
            !it.isFinalized &&
                it.status.equals("active", ignoreCase = true) &&
                it.isPublished &&
                (it.drawTime == null || it.drawTime!! > state.currentTimeMs)
        }
    }
    val normalPools = remember(activePools) { activePools.filter { !it.isVipOnly } }
    val vipPools = remember(activePools) { activePools.filter { it.isVipOnly } }
    val topJackpot = remember(activePools) { activePools.maxOfOrNull { it.poolPrize } ?: 0.0 }
    val completedPools = remember(state.events) {
        state.events.filter { it.isFinalized }.take(6)
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        // Website CasinoLobby Hero Card (Four Digit Lucky Lottery)
        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(20.dp),
            color = EarnFlowColors.HeroGradMid,
            border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle)
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(
                        Brush.linearGradient(
                            colors = listOf(
                                EarnFlowColors.HeroGradStart,
                                EarnFlowColors.HeroGradMid,
                                EarnFlowColors.HeroGradEnd
                            )
                        )
                    )
                    .padding(if (spec.isUltraCompact) 14.dp else 18.dp)
            ) {
                val heroStats: @Composable () -> Unit = {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Surface(
                            modifier = Modifier.weight(1f),
                            color = EarnFlowColors.SurfaceRecessed.copy(alpha = 0.85f),
                            shape = RoundedCornerShape(14.dp),
                            border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle)
                        ) {
                            Column(modifier = Modifier.padding(12.dp)) {
                                Text(
                                    text = "LIVE POOLS",
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = EarnFlowColors.TextMuted
                                )
                                Spacer(Modifier.height(4.dp))
                                Text(
                                    text = "${activePools.size}",
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = 18.sp,
                                    fontWeight = FontWeight.Black,
                                    color = EarnFlowColors.EmeraldBright
                                )
                            }
                        }
                        Surface(
                            modifier = Modifier.weight(1f),
                            color = EarnFlowColors.SurfaceRecessed.copy(alpha = 0.85f),
                            shape = RoundedCornerShape(14.dp),
                            border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle)
                        ) {
                            Column(modifier = Modifier.padding(12.dp)) {
                                Text(
                                    text = "TOP JACKPOT",
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = EarnFlowColors.TextMuted
                                )
                                Spacer(Modifier.height(4.dp))
                                Text(
                                    text = "$${String.format(Locale.US, "%.0f", topJackpot)}",
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = 18.sp,
                                    fontWeight = FontWeight.Black,
                                    color = EarnFlowColors.GoldSecondary
                                )
                            }
                        }
                    }
                }

                val heroArtwork: @Composable (androidx.compose.ui.unit.Dp) -> Unit = { imgSize ->
                    Box(
                        modifier = Modifier
                            .size(imgSize)
                            .clip(RoundedCornerShape(16.dp))
                            .border(2.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.65f), RoundedCornerShape(16.dp))
                    ) {
                        Image(
                            painter = painterResource(id = R.drawable.four_digit_lottery),
                            contentDescription = "Four Digit Lucky Lottery",
                            modifier = Modifier.fillMaxSize(),
                            contentScale = ContentScale.Crop
                        )
                    }
                }

                if (spec.widthDp >= 768) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(18.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        heroArtwork(112.dp)
                        Column(modifier = Modifier.weight(1f)) {
                            StatusPill(
                                text = "● OFFICIAL LUCKY DRAW",
                                containerColor = EarnFlowColors.Emerald.copy(alpha = 0.14f),
                                contentColor = EarnFlowColors.EmeraldBright
                            )
                            Spacer(Modifier.height(8.dp))
                            Text(
                                text = "Four Digit Lucky Lottery",
                                fontSize = 24.sp,
                                fontWeight = FontWeight.Black,
                                color = EarnFlowColors.TextPrimary
                            )
                            Spacer(Modifier.height(4.dp))
                            Text(
                                text = "Transparent 4-digit crypto draws (0000 - 9999) with instant on-platform settlements and direct TRC-20 USDT payouts.",
                                fontSize = 12.sp,
                                color = EarnFlowColors.TextMuted
                            )
                            if (!state.isAuthenticated) {
                                Spacer(Modifier.height(10.dp))
                                GoldActionButton(
                                    text = "Sign In / Create Account",
                                    onClick = onOpenAuth
                                )
                            }
                        }
                        Box(modifier = Modifier.width(260.dp)) {
                            heroStats()
                        }
                    }
                } else {
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            heroArtwork(if (spec.isUltraCompact) 72.dp else 88.dp)
                            Column(modifier = Modifier.weight(1f)) {
                                StatusPill(
                                    text = "● OFFICIAL LUCKY DRAW",
                                    containerColor = EarnFlowColors.Emerald.copy(alpha = 0.14f),
                                    contentColor = EarnFlowColors.EmeraldBright
                                )
                                Spacer(Modifier.height(6.dp))
                                Text(
                                    text = "Four Digit Lucky Lottery",
                                    fontSize = if (spec.isUltraCompact) 17.sp else 20.sp,
                                    fontWeight = FontWeight.Black,
                                    color = EarnFlowColors.TextPrimary
                                )
                            }
                        }
                        Text(
                            text = "Transparent 4-digit crypto draws (0000 - 9999) with instant settlements and direct TRC-20 USDT payouts.",
                            fontSize = 12.sp,
                            color = EarnFlowColors.TextMuted
                        )
                        heroStats()
                        if (!state.isAuthenticated) {
                            GoldActionButton(
                                text = "Sign In / Create Account",
                                onClick = onOpenAuth,
                                modifier = Modifier.fillMaxWidth()
                            )
                        }
                    }
                }
            }
        }

        if (state.isAuthenticated) {
            ResponsiveGrid(
                items = listOf(
                    Triple("Available Balance", EarnFlowFormatters.usdt(state.wallet.balance), EarnFlowColors.EmeraldBright),
                    Triple("Lifetime Won", EarnFlowFormatters.usdt(state.wallet.lifetimeWon), EarnFlowColors.GoldSecondary),
                    Triple("Active Tickets", "${state.tickets.count { it.status == "active" }}", EarnFlowColors.Cyan)
                )
            ) { (label, value, color) ->
                StatMetricCard(label = label, value = value, accentColor = color)
            }
        }

        // Available Pool Header matching CasinoLobby.tsx
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = "Available Pool",
                fontSize = if (spec.isUltraCompact) 16.sp else 18.sp,
                fontWeight = FontWeight.Black,
                color = EarnFlowColors.TextPrimary
            )
            StatusPill(
                text = "${activePools.size} Live",
                containerColor = EarnFlowColors.Emerald.copy(alpha = 0.14f),
                contentColor = EarnFlowColors.EmeraldBright
            )
        }

        if (activePools.isEmpty()) {
            EarnFlowCard {
                Text(
                    text = "No active pools right now. Check back shortly.",
                    color = EarnFlowColors.TextMuted,
                    fontSize = 13.sp
                )
            }
        } else {
            if (normalPools.isNotEmpty()) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        text = "NORMAL EVENTS",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                        color = EarnFlowColors.TextSoft
                    )
                    StatusPill(
                        text = "${normalPools.size}",
                        containerColor = EarnFlowColors.Emerald.copy(alpha = 0.14f),
                        contentColor = EarnFlowColors.EmeraldBright
                    )
                }
                ResponsiveGrid(items = normalPools) { event ->
                    EventPoolCard(
                        event = event,
                        nowMs = state.currentTimeMs,
                        isUserVip = state.profile?.isEffectiveVip == true,
                        onEnter = { onEnterEvent(event) }
                    )
                }
            }

            if (vipPools.isNotEmpty()) {
                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(18.dp),
                    color = EarnFlowColors.GoldSecondary.copy(alpha = 0.06f),
                    border = BorderStroke(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.28f))
                ) {
                    Column(
                        modifier = Modifier.padding(if (spec.isUltraCompact) 12.dp else 16.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = "VIP EXCLUSIVE EVENTS",
                                fontSize = 12.sp,
                                fontWeight = FontWeight.ExtraBold,
                                color = EarnFlowColors.GoldSecondary
                            )
                            if (state.profile?.isEffectiveVip != true) {
                                StatusPill(
                                    text = "VIP REQUIRED",
                                    containerColor = EarnFlowColors.GoldSecondary.copy(alpha = 0.16f),
                                    contentColor = EarnFlowColors.GoldSecondary
                                )
                            }
                        }
                        ResponsiveGrid(items = vipPools) { event ->
                            EventPoolCard(
                                event = event,
                                nowMs = state.currentTimeMs,
                                isUserVip = state.profile?.isEffectiveVip == true,
                                onEnter = { onEnterEvent(event) }
                            )
                        }
                    }
                }
            }
        }

        if (completedPools.isNotEmpty()) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "Recent Official Results",
                    fontSize = 16.sp,
                    fontWeight = FontWeight.ExtraBold,
                    color = EarnFlowColors.TextPrimary
                )
                TextButton(onClick = onViewResults) {
                    Text("View All", color = EarnFlowColors.GoldSecondary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                }
            }
            ResponsiveGrid(items = completedPools) { event ->
                EarnFlowCard {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = event.title,
                                fontWeight = FontWeight.Bold,
                                color = EarnFlowColors.TextPrimary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                text = "Pool: ${EarnFlowFormatters.usdt(event.poolPrize)} • ${event.ticketsSold} tickets",
                                fontSize = 11.sp,
                                color = EarnFlowColors.TextMuted
                            )
                        }
                        StatusPill(
                            text = event.resolvedWinningCodes.joinToString(", ").ifBlank { "SETTLED" },
                            containerColor = EarnFlowColors.Emerald.copy(alpha = 0.16f),
                            contentColor = EarnFlowColors.EmeraldBright
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun EventPoolCard(
    event: LotteryEvent,
    nowMs: Long,
    isUserVip: Boolean,
    onEnter: () -> Unit
) {
    val lockedVip = event.isVipOnly && !isUserVip
    EarnFlowCard(
        containerColor = EarnFlowColors.SurfaceCard,
        borderColor = if (event.isVipOnly) EarnFlowColors.GoldBorder else EarnFlowColors.BorderSubtle
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                StatusPill(
                    text = if (event.isPaused) "PAUSED" else "● LIVE ${EarnFlowFormatters.countdown(event.drawTime, nowMs)}",
                    containerColor = EarnFlowColors.SurfaceRecessed,
                    contentColor = if (event.isPaused) EarnFlowColors.Danger else EarnFlowColors.EmeraldBright
                )
                StatusPill(
                    text = if (event.isVipOnly) "VIP" else "NORMAL",
                    containerColor = if (event.isVipOnly) EarnFlowColors.GoldSecondary.copy(alpha = 0.16f) else EarnFlowColors.SurfaceElevated,
                    contentColor = if (event.isVipOnly) EarnFlowColors.GoldSecondary else EarnFlowColors.TextMuted
                )
            }
            Text(
                text = "#${event.id.take(6).uppercase(Locale.US)}",
                fontFamily = FontFamily.Monospace,
                fontSize = 10.sp,
                color = EarnFlowColors.TextMuted
            )
        }
        Spacer(Modifier.height(10.dp))
        Text(
            text = event.title,
            fontSize = 16.sp,
            fontWeight = FontWeight.ExtraBold,
            color = EarnFlowColors.TextPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        Spacer(Modifier.height(2.dp))
        Text(
            text = "4-digit transparent crypto draw",
            fontSize = 11.sp,
            color = EarnFlowColors.TextMuted
        )
        Spacer(Modifier.height(10.dp))

        // Website LotteryCard dark recessed Jackpot Box + 2-column Ticket Price / Sold
        Surface(
            modifier = Modifier.fillMaxWidth(),
            color = EarnFlowColors.SurfaceRecessed,
            shape = RoundedCornerShape(12.dp),
            border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle)
        ) {
            Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = "JACKPOT POOL",
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Bold,
                    color = EarnFlowColors.TextMuted
                )
                Text(
                    text = EarnFlowFormatters.usdt(event.poolPrize),
                    fontFamily = FontFamily.Monospace,
                    fontSize = 20.sp,
                    fontWeight = FontWeight.Black,
                    color = EarnFlowColors.GoldSecondary
                )
                HorizontalDivider(color = EarnFlowColors.BorderSubtle)
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Column {
                        Text("TICKET PRICE", fontSize = 9.sp, color = EarnFlowColors.TextMuted, fontWeight = FontWeight.Bold)
                        Text(
                            text = EarnFlowFormatters.usdt(event.ticketPrice),
                            fontFamily = FontFamily.Monospace,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                            color = EarnFlowColors.TextPrimary
                        )
                    }
                    Column(horizontalAlignment = Alignment.End) {
                        Text("TICKETS SOLD", fontSize = 9.sp, color = EarnFlowColors.TextMuted, fontWeight = FontWeight.Bold)
                        Text(
                            text = "${event.ticketsSold} Sold",
                            fontFamily = FontFamily.Monospace,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                            color = EarnFlowColors.EmeraldBright
                        )
                    }
                }
            }
        }

        Spacer(Modifier.height(12.dp))
        GoldActionButton(
            text = when {
                event.isPaused -> "Pool Paused"
                lockedVip -> "VIP Membership Required"
                else -> "Enter 4-Digit Draw"
            },
            enabled = !event.isPaused && !lockedVip,
            onClick = onEnter,
            modifier = Modifier.fillMaxWidth()
        )
    }
}

@Composable
fun TicketsAndResultsScreen(state: UserUiState, contentPadding: PaddingValues) {
    val spec = LocalResponsiveSpec.current
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text(
            text = "My Tickets (${state.tickets.size})",
            fontSize = 18.sp,
            fontWeight = FontWeight.ExtraBold,
            color = EarnFlowColors.TextPrimary
        )
        if (state.tickets.isEmpty()) {
            EarnFlowCard {
                Text(
                    "You have not purchased any lottery tickets yet.",
                    color = EarnFlowColors.TextMuted,
                    fontSize = 13.sp
                )
            }
        } else {
            ResponsiveGrid(items = state.tickets) { t ->
                val isWon = t.status.equals("won", ignoreCase = true) || t.wonAmount > 0
                EarnFlowCard(
                    borderColor = if (isWon) EarnFlowColors.Emerald.copy(alpha = 0.5f) else EarnFlowColors.BorderSubtle
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "#${t.ticketNumber}",
                            fontFamily = FontFamily.Monospace,
                            fontSize = 20.sp,
                            fontWeight = FontWeight.Black,
                            color = EarnFlowColors.GoldPrimary
                        )
                        StatusPill(
                            text = if (isWon) "WON +${EarnFlowFormatters.usdt(t.wonAmount)}" else t.status.uppercase(),
                            containerColor = if (isWon) EarnFlowColors.Emerald.copy(alpha = 0.16f) else EarnFlowColors.SurfaceElevated,
                            contentColor = if (isWon) EarnFlowColors.Emerald else EarnFlowColors.TextMuted
                        )
                    }
                    Spacer(Modifier.height(6.dp))
                    Text(
                        text = t.eventTitle ?: "Lottery Pool",
                        fontWeight = FontWeight.SemiBold,
                        color = EarnFlowColors.TextPrimary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = "Paid: ${EarnFlowFormatters.usdt(t.price)}",
                        fontSize = 11.sp,
                        color = EarnFlowColors.TextMuted
                    )
                }
            }
        }
    }
}

@Composable
fun WalletScreen(
    state: UserUiState,
    contentPadding: PaddingValues,
    onCreateDeposit: (Double) -> Unit,
    onRequestWithdrawal: (Double, String) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    var depositAmount by remember { mutableStateOf("20") }
    var withdrawAmount by remember { mutableStateOf("") }
    var trc20Address by remember(state.profile?.trc20Address) {
        mutableStateOf(state.profile?.trc20Address.orEmpty())
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        ResponsiveGrid(
            items = listOf(
                Triple("USDT Balance", EarnFlowFormatters.usdt(state.wallet.balance), EarnFlowColors.Emerald),
                Triple("Lifetime Won", EarnFlowFormatters.usdt(state.wallet.lifetimeWon), EarnFlowColors.GoldPrimary)
            )
        ) { (label, valText, color) ->
            StatMetricCard(label = label, value = valText, subtext = "Network: TRC-20", accentColor = color)
        }

        ResponsiveGrid(
            items = listOf("deposit", "withdraw")
        ) { mode ->
            if (mode == "deposit") {
                EarnFlowCard {
                    Text("Deposit USDT (TRC-20)", fontWeight = FontWeight.Bold, fontSize = 16.sp, color = EarnFlowColors.TextPrimary)
                    Spacer(Modifier.height(6.dp))
                    Text("Min 20 USDT • Max 500 USDT via NOWPayments", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                    Spacer(Modifier.height(10.dp))
                    OutlinedTextField(
                        value = depositAmount,
                        onValueChange = { depositAmount = it },
                        label = { Text("Deposit Amount (USDT)") },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Spacer(Modifier.height(10.dp))
                    GoldActionButton(
                        text = "Create Deposit Invoice",
                        enabled = !state.isBusy,
                        onClick = {
                            val amt = depositAmount.toDoubleOrNull() ?: 0.0
                            onCreateDeposit(amt)
                        },
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            } else {
                EarnFlowCard {
                    Text("Withdraw USDT (TRC-20)", fontWeight = FontWeight.Bold, fontSize = 16.sp, color = EarnFlowColors.TextPrimary)
                    Spacer(Modifier.height(6.dp))
                    Text("24-hour queued processing to your TRC-20 address", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                    Spacer(Modifier.height(10.dp))
                    OutlinedTextField(
                        value = withdrawAmount,
                        onValueChange = { withdrawAmount = it },
                        label = { Text("Withdrawal Amount (USDT)") },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Spacer(Modifier.height(8.dp))
                    OutlinedTextField(
                        value = trc20Address,
                        onValueChange = { trc20Address = it },
                        label = { Text("TRC-20 Address (Starts with T)") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Spacer(Modifier.height(10.dp))
                    GoldActionButton(
                        text = "Request Withdrawal",
                        enabled = !state.isBusy,
                        onClick = {
                            val amt = withdrawAmount.toDoubleOrNull() ?: 0.0
                            onRequestWithdrawal(amt, trc20Address)
                        },
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        }

        if (state.withdrawals.isNotEmpty()) {
            Text("Withdrawal History", fontWeight = FontWeight.Bold, fontSize = 15.sp, color = EarnFlowColors.TextPrimary)
            ResponsiveGrid(items = state.withdrawals.take(10)) { w ->
                EarnFlowCard {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text(EarnFlowFormatters.usdt(w.amount), fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary)
                        StatusPill(
                            text = w.status.uppercase(),
                            containerColor = EarnFlowColors.SurfaceElevated,
                            contentColor = if (w.status == "completed") EarnFlowColors.Emerald else EarnFlowColors.GoldPrimary
                        )
                    }
                    Text("To: ${w.destinationAddress}", fontSize = 11.sp, color = EarnFlowColors.TextMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }

        if (state.ledger.isNotEmpty()) {
            Text("Recent Wallet Ledger", fontWeight = FontWeight.Bold, fontSize = 15.sp, color = EarnFlowColors.TextPrimary)
            ResponsiveGrid(items = state.ledger.take(12)) { entry ->
                EarnFlowCard {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text(entry.transactionType.uppercase(), fontWeight = FontWeight.Bold, fontSize = 12.sp, color = EarnFlowColors.TextPrimary)
                        Text(
                            text = EarnFlowFormatters.usdt(entry.amount),
                            fontFamily = FontFamily.Monospace,
                            fontWeight = FontWeight.Bold,
                            color = if (entry.amount >= 0) EarnFlowColors.Emerald else EarnFlowColors.Danger
                        )
                    }
                    if (!entry.description.isNullOrBlank()) {
                        Text(entry.description!!, fontSize = 11.sp, color = EarnFlowColors.TextMuted, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        }
    }
}

@Composable
fun RewardsAndLeaderboardScreen(
    state: UserUiState,
    contentPadding: PaddingValues,
    onClaimDaily: () -> Unit,
    onSpinWheel: () -> Unit,
    onBuyVip: (String) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        ResponsiveGrid(items = listOf("daily", "spin")) { cardType ->
            if (cardType == "daily") {
                EarnFlowCard(borderColor = EarnFlowColors.GoldBorder) {
                    Text("Daily Check-In Bonus", fontWeight = FontWeight.Bold, fontSize = 16.sp, color = EarnFlowColors.TextPrimary)
                    Spacer(Modifier.height(6.dp))
                    Text(
                        text = "Streak Day ${state.dailyReward.streakDay} • Reward: ${EarnFlowFormatters.usdt(state.dailyReward.nextRewardAmount)}",
                        fontSize = 12.sp,
                        color = EarnFlowColors.Emerald
                    )
                    Spacer(Modifier.height(10.dp))
                    GoldActionButton(
                        text = if (state.dailyReward.canClaim) "Claim Daily Bonus" else "Wait ${state.dailyReward.secondsRemaining}s",
                        enabled = state.dailyReward.canClaim && !state.isBusy,
                        onClick = onClaimDaily,
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            } else {
                EarnFlowCard {
                    Text("Lucky Spin Wheel", fontWeight = FontWeight.Bold, fontSize = 16.sp, color = EarnFlowColors.TextPrimary)
                    Spacer(Modifier.height(6.dp))
                    Text("Spin for instant USDT bonus credits.", fontSize = 12.sp, color = EarnFlowColors.TextMuted)
                    Spacer(Modifier.height(10.dp))
                    GoldActionButton(
                        text = "Spin Lucky Wheel",
                        enabled = !state.isBusy,
                        onClick = onSpinWheel,
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        }

        Text("VIP Membership Plans", fontSize = 16.sp, fontWeight = FontWeight.ExtraBold, color = EarnFlowColors.TextPrimary)
        ResponsiveGrid(items = state.vipPlans) { plan ->
            EarnFlowCard(borderColor = EarnFlowColors.GoldBorder) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    Text(plan.label, fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary)
                    if (plan.discountPercent > 0) {
                        StatusPill("${plan.discountPercent}% OFF", EarnFlowColors.Emerald.copy(alpha = 0.16f), EarnFlowColors.Emerald)
                    }
                }
                Spacer(Modifier.height(6.dp))
                Text(EarnFlowFormatters.usdt(plan.priceUsdt), fontWeight = FontWeight.Black, fontSize = 18.sp, color = EarnFlowColors.GoldPrimary)
                Spacer(Modifier.height(10.dp))
                GoldActionButton(
                    text = if (state.profile?.isEffectiveVip == true) "Extend VIP" else "Activate VIP",
                    enabled = !state.isBusy,
                    onClick = { onBuyVip(plan.id) },
                    modifier = Modifier.fillMaxWidth()
                )
            }
        }

        Text("Top Winners Leaderboard", fontSize = 16.sp, fontWeight = FontWeight.ExtraBold, color = EarnFlowColors.TextPrimary)
        if (state.leaderboard.isEmpty()) {
            EarnFlowCard { Text("Leaderboard updates as draws settle.", color = EarnFlowColors.TextMuted, fontSize = 12.sp) }
        } else {
            ResponsiveGrid(items = state.leaderboard.take(10)) { row ->
                EarnFlowCard {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("@${row.username ?: "player"}", fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary)
                        Text(EarnFlowFormatters.usdt(row.totalWon), fontWeight = FontWeight.Bold, color = EarnFlowColors.Emerald)
                    }
                    Text("${row.totalWins} wins • ${row.totalTickets} tickets", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                }
            }
        }
    }
}

@Composable
fun ProfileAndSupportScreen(
    state: UserUiState,
    contentPadding: PaddingValues,
    onSaveTrc20: (String) -> Unit,
    onSubmitSupport: (String, String) -> Unit,
    onSignOut: () -> Unit
) {
    val spec = LocalResponsiveSpec.current
    var trcInput by remember(state.profile?.trc20Address) {
        mutableStateOf(state.profile?.trc20Address.orEmpty())
    }
    var subject by remember { mutableStateOf("") }
    var message by remember { mutableStateOf("") }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        EarnFlowCard(borderColor = EarnFlowColors.GoldBorder) {
            Text(
                text = "@${state.profile?.username ?: "player"}",
                fontSize = 20.sp,
                fontWeight = FontWeight.Black,
                color = EarnFlowColors.TextPrimary
            )
            Text(
                text = state.profile?.email.orEmpty(),
                fontSize = 12.sp,
                color = EarnFlowColors.TextMuted
            )
            Spacer(Modifier.height(8.dp))
            StatusPill(
                text = if (state.profile?.isEffectiveVip == true) "VIP PLAYER" else "NORMAL PLAYER",
                containerColor = EarnFlowColors.GoldPrimary.copy(alpha = 0.16f),
                contentColor = EarnFlowColors.GoldPrimary
            )
        }

        EarnFlowCard {
            Text("Saved TRC-20 Payout Address", fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary)
            Spacer(Modifier.height(8.dp))
            OutlinedTextField(
                value = trcInput,
                onValueChange = { trcInput = it },
                label = { Text("TRC-20 Address") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            Spacer(Modifier.height(10.dp))
            GoldActionButton(
                text = "Save TRC-20 Address",
                enabled = !state.isBusy,
                onClick = { onSaveTrc20(trcInput) },
                modifier = Modifier.fillMaxWidth()
            )
        }

        EarnFlowCard {
            Text("Contact Support Desk", fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary)
            Spacer(Modifier.height(8.dp))
            OutlinedTextField(
                value = subject,
                onValueChange = { subject = it },
                label = { Text("Subject") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            Spacer(Modifier.height(8.dp))
            OutlinedTextField(
                value = message,
                onValueChange = { message = it },
                label = { Text("Describe your issue") },
                minLines = 3,
                modifier = Modifier.fillMaxWidth()
            )
            Spacer(Modifier.height(10.dp))
            GoldActionButton(
                text = "Submit Support Ticket",
                enabled = !state.isBusy && message.isNotBlank(),
                onClick = {
                    onSubmitSupport(subject, message)
                    subject = ""
                    message = ""
                },
                modifier = Modifier.fillMaxWidth()
            )
        }

        OutlinedButton(
            onClick = onSignOut,
            modifier = Modifier.fillMaxWidth(),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = EarnFlowColors.Danger)
        ) {
            Text("Sign Out", fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
fun AuthDialog(
    state: UserUiState,
    onDismiss: () -> Unit,
    onSignIn: (String, String) -> Unit,
    onRequestSignup: (String, String, String) -> Unit,
    onVerifySignupOtp: (String) -> Unit,
    onResendOtp: () -> Unit,
    onResetSignup: () -> Unit,
    onRequestRecovery: (String) -> Unit,
    onCompleteRecovery: (String, String) -> Unit
) {
    var mode by remember { mutableStateOf(0) } // 0 = Sign In, 1 = Create Account, 2 = Forgot
    var email by remember { mutableStateOf("") }
    var username by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var otpCode by remember { mutableStateOf("") }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = EarnFlowColors.SurfaceCard,
        title = {
            Text(
                text = when (mode) {
                    1 -> if (state.signupStep == 2) "Verify Email OTP" else "Create Account"
                    2 -> "Reset Password"
                    else -> "Sign In to EarnFlow"
                },
                color = EarnFlowColors.TextPrimary,
                fontWeight = FontWeight.Bold
            )
        },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                if (mode != 2) {
                    TabRow(selectedTabIndex = mode, containerColor = EarnFlowColors.SurfaceDark) {
                        Tab(selected = mode == 0, onClick = { mode = 0 }, text = { Text("Sign In", fontSize = 12.sp) })
                        Tab(selected = mode == 1, onClick = { mode = 1 }, text = { Text("Create", fontSize = 12.sp) })
                    }
                }

                if (!state.authError.isNullOrBlank()) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(EarnFlowColors.DangerContainer, RoundedCornerShape(8.dp))
                            .border(1.dp, EarnFlowColors.Danger.copy(alpha = 0.4f), RoundedCornerShape(8.dp))
                            .padding(10.dp)
                    ) {
                        Text(state.authError!!, color = Color(0xFFFCA5A5), fontSize = 12.sp)
                    }
                }

                when (mode) {
                    0 -> {
                        OutlinedTextField(
                            value = email,
                            onValueChange = { email = it },
                            label = { Text("Email Address") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                        OutlinedTextField(
                            value = password,
                            onValueChange = { password = it },
                            label = { Text("Password") },
                            visualTransformation = PasswordVisualTransformation(),
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                        TextButton(onClick = { mode = 2 }) {
                            Text("Forgot Password?", color = EarnFlowColors.GoldPrimary, fontSize = 12.sp)
                        }
                    }
                    1 -> {
                        if (state.signupStep == 1) {
                            OutlinedTextField(
                                value = email,
                                onValueChange = { email = it },
                                label = { Text("Email Address") },
                                singleLine = true,
                                modifier = Modifier.fillMaxWidth()
                            )
                            OutlinedTextField(
                                value = username,
                                onValueChange = { username = it },
                                label = { Text("User ID (3-20 chars)") },
                                singleLine = true,
                                modifier = Modifier.fillMaxWidth()
                            )
                            OutlinedTextField(
                                value = password,
                                onValueChange = { password = it },
                                label = { Text("Password (Min. 8 chars)") },
                                visualTransformation = PasswordVisualTransformation(),
                                singleLine = true,
                                modifier = Modifier.fillMaxWidth()
                            )
                        } else {
                            Text(
                                "Enter the 6-digit code sent to ${state.signupPendingEmail}:",
                                color = EarnFlowColors.TextMuted,
                                fontSize = 12.sp
                            )
                            OutlinedTextField(
                                value = otpCode,
                                onValueChange = { otpCode = it.filter(Char::isDigit).take(6) },
                                label = { Text("6-Digit OTP") },
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                                singleLine = true,
                                modifier = Modifier.fillMaxWidth()
                            )
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                TextButton(onClick = onResetSignup) { Text("Edit Details", fontSize = 11.sp) }
                                TextButton(
                                    enabled = state.otpCooldownSeconds <= 0 && !state.isBusy,
                                    onClick = onResendOtp
                                ) {
                                    Text(
                                        if (state.otpCooldownSeconds > 0) "Resend in ${state.otpCooldownSeconds}s" else "Resend OTP",
                                        fontSize = 11.sp
                                    )
                                }
                            }
                        }
                    }
                    else -> {
                        if (state.recoveryStep == 1) {
                            OutlinedTextField(
                                value = email,
                                onValueChange = { email = it },
                                label = { Text("Registered Email") },
                                singleLine = true,
                                modifier = Modifier.fillMaxWidth()
                            )
                        } else {
                            OutlinedTextField(
                                value = otpCode,
                                onValueChange = { otpCode = it.filter(Char::isDigit).take(6) },
                                label = { Text("6-Digit Reset OTP") },
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                                singleLine = true,
                                modifier = Modifier.fillMaxWidth()
                            )
                            OutlinedTextField(
                                value = password,
                                onValueChange = { password = it },
                                label = { Text("New Password (Min. 8 chars)") },
                                visualTransformation = PasswordVisualTransformation(),
                                singleLine = true,
                                modifier = Modifier.fillMaxWidth()
                            )
                        }
                        TextButton(onClick = { mode = 0 }) {
                            Text("← Back to Sign In", fontSize = 12.sp)
                        }
                    }
                }
            }
        },
        confirmButton = {
            Button(
                enabled = !state.isBusy,
                onClick = {
                    when (mode) {
                        0 -> onSignIn(email, password)
                        1 -> if (state.signupStep == 1) onRequestSignup(email, username, password) else onVerifySignupOtp(otpCode)
                        else -> if (state.recoveryStep == 1) onRequestRecovery(email) else onCompleteRecovery(otpCode, password)
                    }
                }
            ) {
                Text(
                    when (mode) {
                        0 -> "Sign In"
                        1 -> if (state.signupStep == 1) "Send OTP" else "Verify & Create"
                        else -> if (state.recoveryStep == 1) "Send Reset OTP" else "Reset Password"
                    }
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Cancel") }
        }
    )
}

@Composable
fun BuyTicketDialog(
    event: LotteryEvent,
    takenNumbers: Set<String>,
    walletBalance: Double,
    isBusy: Boolean,
    onDismiss: () -> Unit,
    onConfirmPurchase: (String) -> Unit
) {
    var digits by remember { mutableStateOf("") }
    val clean = digits.filter(Char::isDigit).take(4)
    val isTaken = clean.length == 4 && takenNumbers.contains(clean)

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = EarnFlowColors.SurfaceCard,
        title = {
            Text(event.title, fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary)
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    "Ticket Price: ${EarnFlowFormatters.usdt(event.ticketPrice)} • Your Balance: ${EarnFlowFormatters.usdt(walletBalance)}",
                    fontSize = 12.sp,
                    color = EarnFlowColors.TextMuted
                )
                OutlinedTextField(
                    value = clean,
                    onValueChange = { digits = it.filter(Char::isDigit).take(4) },
                    label = { Text("Enter 4-Digit Number (0000–9999)") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedButton(
                    onClick = {
                        var candidate: String
                        var tries = 0
                        do {
                            candidate = Random.nextInt(0, 10000).toString().padStart(4, '0')
                            tries++
                        } while (takenNumbers.contains(candidate) && tries < 40)
                        digits = candidate
                    },
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text("Quick Pick Random Number")
                }
                if (isTaken) {
                    Text("Number $clean is already taken in this round.", color = EarnFlowColors.Danger, fontSize = 12.sp)
                }
            }
        },
        confirmButton = {
            GoldActionButton(
                text = "Buy Ticket",
                enabled = !isBusy && clean.length == 4 && !isTaken && walletBalance >= event.ticketPrice,
                onClick = { onConfirmPurchase(clean) }
            )
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Close") }
        }
    )
}

@Composable
fun NotificationsSheet(
    notifications: List<UserNotification>,
    onDismiss: () -> Unit,
    onMarkRead: (String) -> Unit
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = EarnFlowColors.SurfaceCard,
        title = { Text("Notifications", fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary) },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                if (notifications.isEmpty()) {
                    Text("No notifications yet.", color = EarnFlowColors.TextMuted, fontSize = 13.sp)
                } else {
                    notifications.take(20).forEach { n ->
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .background(EarnFlowColors.SurfaceElevated, RoundedCornerShape(10.dp))
                                .padding(10.dp)
                        ) {
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                Text(n.title, fontWeight = FontWeight.Bold, fontSize = 13.sp, color = EarnFlowColors.TextPrimary)
                                if (!n.isRead) {
                                    TextButton(onClick = { onMarkRead(n.id) }) {
                                        Text("Mark Read", fontSize = 10.sp)
                                    }
                                }
                            }
                            Text(n.message, fontSize = 12.sp, color = EarnFlowColors.TextMuted)
                        }
                        HorizontalDivider(color = EarnFlowColors.BorderSubtle)
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Close") }
        }
    )
}

@Composable
fun ResultsViewScreen(state: UserUiState, contentPadding: PaddingValues) {
    val spec = LocalResponsiveSpec.current
    val settledEvents = remember(state.events) {
        state.events.filter { it.isFinalized || it.resolvedWinningCodes.isNotEmpty() }
    }
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text(
            text = "Official Draw Results (${settledEvents.size})",
            fontSize = 18.sp,
            fontWeight = FontWeight.ExtraBold,
            color = EarnFlowColors.TextPrimary
        )
        if (settledEvents.isEmpty()) {
            EarnFlowCard {
                Text(
                    "No finalized lottery draw results yet.",
                    color = EarnFlowColors.TextMuted,
                    fontSize = 13.sp
                )
            }
        } else {
            ResponsiveGrid(items = settledEvents) { ev ->
                EarnFlowCard(borderColor = EarnFlowColors.GoldBorder) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(ev.title, fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary)
                            Text(
                                "Jackpot: ${EarnFlowFormatters.usdt(ev.poolPrize)} • ${ev.ticketsSold} tickets",
                                fontSize = 11.sp,
                                color = EarnFlowColors.TextMuted
                            )
                        }
                        StatusPill(
                            text = ev.resolvedWinningCodes.joinToString(", ").ifBlank { "SETTLED" },
                            containerColor = EarnFlowColors.Emerald.copy(alpha = 0.16f),
                            contentColor = EarnFlowColors.EmeraldBright
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun LeaderboardScreen(state: UserUiState, contentPadding: PaddingValues) {
    val spec = LocalResponsiveSpec.current
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text(
            text = "Top Winners Leaderboard",
            fontSize = 18.sp,
            fontWeight = FontWeight.ExtraBold,
            color = EarnFlowColors.TextPrimary
        )
        if (state.leaderboard.isEmpty()) {
            EarnFlowCard {
                Text("Leaderboard updates as draws settle.", color = EarnFlowColors.TextMuted, fontSize = 13.sp)
            }
        } else {
            ResponsiveGrid(items = state.leaderboard.take(25)) { row ->
                EarnFlowCard {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("@${row.username ?: "player"}", fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary)
                        Text(
                            EarnFlowFormatters.usdt(row.totalWon),
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            color = EarnFlowColors.EmeraldBright
                        )
                    }
                    Text("${row.totalWins} wins • ${row.totalTickets} tickets", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                }
            }
        }
    }
}
