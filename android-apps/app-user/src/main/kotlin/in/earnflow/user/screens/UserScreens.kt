package `in`.earnflow.user.screens

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.widget.Toast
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
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.automirrored.filled.Login
import androidx.compose.material.icons.automirrored.filled.Logout
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.AlternateEmail
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.CardGiftcard
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Shield
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.SupportAgent
import androidx.compose.material.icons.filled.WorkspacePremium
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.PrimaryTabRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.ui.EarnFlowCard
import `in`.earnflow.core.ui.EarnFlowColors
import `in`.earnflow.core.ui.EarnFlowFormatters
import `in`.earnflow.core.ui.EarnFlowInputField
import `in`.earnflow.core.ui.GoldActionButton
import `in`.earnflow.core.ui.LocalResponsiveSpec
import `in`.earnflow.core.ui.ResponsiveGrid
import `in`.earnflow.core.ui.StatMetricCard
import `in`.earnflow.core.ui.StatusPill
import `in`.earnflow.user.R
import `in`.earnflow.user.UserUiState
import java.util.Locale

private fun copyToClipboard(context: Context, label: String, text: String) {
    val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
    cm.setPrimaryClip(ClipData.newPlainText(label, text))
    Toast.makeText(context, "$label copied!", Toast.LENGTH_SHORT).show()
}

@Composable
fun AuthRequiredPromptScreen(
    title: String,
    contentPadding: PaddingValues,
    onLogin: () -> Unit,
    onHome: () -> Unit
) {
    Box(
        modifier = Modifier
            .fillMaxSize()
            .padding(contentPadding),
        contentAlignment = Alignment.Center
    ) {
        EarnFlowCard(
            modifier = Modifier.widthIn(max = 460.dp),
            containerColor = EarnFlowColors.SurfaceCard,
            borderColor = EarnFlowColors.GoldSecondary.copy(alpha = 0.3f)
        ) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(62.dp)
                        .clip(RoundedCornerShape(18.dp))
                        .background(EarnFlowColors.GoldAmber500.copy(alpha = 0.12f))
                        .border(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.35f), RoundedCornerShape(18.dp)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(Icons.Default.Lock, contentDescription = null, tint = EarnFlowColors.GoldSecondary, modifier = Modifier.size(30.dp))
                }
                StatusPill(
                    text = "AUTHENTICATION REQUIRED",
                    containerColor = EarnFlowColors.GoldAmber500.copy(alpha = 0.15f),
                    contentColor = EarnFlowColors.GoldSecondary
                )
                Text("Please Log In", fontSize = 20.sp, fontWeight = FontWeight.Black, color = Color.White)
                Text(
                    text = "You must log in to access $title. Guests can explore the public lottery lobby and view active pools.",
                    fontSize = 12.sp,
                    color = EarnFlowColors.TextWarmMuted,
                    textAlign = TextAlign.Center
                )
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Button(
                        onClick = onLogin,
                        modifier = Modifier.weight(1f).height(44.dp),
                        shape = RoundedCornerShape(12.dp),
                        colors = ButtonDefaults.buttonColors(containerColor = EarnFlowColors.GoldSecondary, contentColor = EarnFlowColors.BaseWell)
                    ) {
                        Icon(Icons.AutoMirrored.Filled.Login, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("Login / Sign Up", fontSize = 12.sp, fontWeight = FontWeight.ExtraBold)
                    }
                    OutlinedButton(
                        onClick = onHome,
                        modifier = Modifier.height(44.dp),
                        shape = RoundedCornerShape(12.dp),
                        border = BorderStroke(1.dp, EarnFlowColors.BorderSlate)
                    ) {
                        Text("Back to Lobby", fontSize = 12.sp, color = EarnFlowColors.TextWarmMuted)
                    }
                }
            }
        }
    }
}

@Composable
fun LobbyScreen(
    state: UserUiState,
    contentPadding: PaddingValues,
    onEnterEvent: (LotteryEvent) -> Unit,
    onOpenVip: () -> Unit,
    onViewResults: () -> Unit,
    onNavigateTab: (String) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    val isVipUser = state.profile?.isEffectiveVip == true

    // Strictly match CasinoLobby.tsx lines 31-87: active/upcoming published events, VIP visible when VIP
    val availableEvents = remember(state.events, state.currentTimeMs) {
        state.events.filter { e ->
            !e.isDeleted &&
                e.isPublished &&
                !e.isFinalized &&
                !e.status.equals("draft", ignoreCase = true) &&
                !e.status.equals("completed", ignoreCase = true) &&
                (e.drawTime == null || e.drawTime!! > state.currentTimeMs)
        }.sortedBy { it.drawTime ?: Long.MAX_VALUE }
    }
    val normalPools = remember(availableEvents) { availableEvents.filter { !it.isVipOnly } }
    val vipPools = remember(availableEvents) { availableEvents.filter { it.isVipOnly } }
    val topJackpot = remember(availableEvents) { availableEvents.maxOfOrNull { it.poolPrize } ?: 0.0 }
    val visibleLobbyEventsCount = normalPools.size + (if (isVipUser) vipPools.size else 0)

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(if (spec.isUltraCompact) 14.dp else 18.dp)
    ) {
        // 1. PRIORITY HERO CARD (Exact CasinoLobby.tsx lines 129-220)
        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(if (spec.widthDp >= 640) 24.dp else 18.dp),
            color = EarnFlowColors.HeroGradMid,
            border = BorderStroke(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.3f))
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
                    .padding(if (spec.isUltraCompact) 12.dp else if (spec.widthDp >= 1024) 22.dp else 16.dp)
            ) {
                // Strictly Two Balanced Stat Cards (Live Pools & Top Jackpot) - ALWAYS grid-cols-2 on every breakpoint!
                val heroStatsPair: @Composable () -> Unit = {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(if (spec.widthDp >= 640) 12.dp else 8.dp)
                    ) {
                        Surface(
                            modifier = Modifier.weight(1f),
                            color = EarnFlowColors.Background.copy(alpha = 0.9f),
                            shape = RoundedCornerShape(14.dp),
                            border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle)
                        ) {
                            Column(
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                                    Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(EarnFlowColors.EmeraldBright))
                                    Text("LIVE POOLS", fontSize = 9.5.sp, fontWeight = FontWeight.Bold, color = EarnFlowColors.TextMuted)
                                }
                                Text(
                                    text = "$visibleLobbyEventsCount Active",
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = if (spec.isUltraCompact) 12.sp else 15.sp,
                                    fontWeight = FontWeight.Black,
                                    color = EarnFlowColors.EmeraldBright
                                )
                            }
                        }

                        Surface(
                            modifier = Modifier.weight(1f),
                            color = EarnFlowColors.Background.copy(alpha = 0.9f),
                            shape = RoundedCornerShape(14.dp),
                            border = BorderStroke(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.22f))
                        ) {
                            Column(
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Text("TOP JACKPOT", fontSize = 9.5.sp, fontWeight = FontWeight.Bold, color = EarnFlowColors.TextMuted)
                                Text(
                                    text = "${String.format(Locale.US, "%,.0f", topJackpot)} USDT",
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = if (spec.isUltraCompact) 11.5.sp else 14.sp,
                                    fontWeight = FontWeight.Black,
                                    color = EarnFlowColors.GoldSecondary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                        }
                    }
                }

                val heroLeftInfo: @Composable () -> Unit = {
                    val imgSize = when {
                        spec.widthDp >= 640 -> 64.dp
                        spec.widthDp >= 380 -> 52.dp
                        else -> 44.dp
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(if (spec.isUltraCompact) 10.dp else 14.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(imgSize)
                                    .clip(RoundedCornerShape(if (spec.widthDp >= 640) 16.dp else 12.dp))
                                    .background(EarnFlowColors.SurfaceRecessed)
                                    .border(2.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.75f), RoundedCornerShape(if (spec.widthDp >= 640) 16.dp else 12.dp))
                            ) {
                                Image(
                                    painter = painterResource(id = R.drawable.four_digit_lottery),
                                    contentDescription = "Four Digit Lucky Lottery",
                                    modifier = Modifier.fillMaxSize(),
                                    contentScale = ContentScale.Crop
                                )
                            }

                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                    StatusPill(
                                        text = "★ Official Lucky Draw",
                                        containerColor = EarnFlowColors.GoldAmber500.copy(alpha = 0.15f),
                                        contentColor = Color(0xFFFCD34D)
                                    )
                                    if (availableEvents.isNotEmpty()) {
                                        StatusPill(
                                            text = "● LIVE",
                                            containerColor = EarnFlowColors.Emerald.copy(alpha = 0.15f),
                                            contentColor = EarnFlowColors.EmeraldBright
                                        )
                                    }
                                }
                                Text(
                                    text = buildAnnotatedString {
                                        withStyle(SpanStyle(color = Color.White, fontWeight = FontWeight.Black)) {
                                            append("Four Digit ")
                                        }
                                        withStyle(SpanStyle(color = EarnFlowColors.GoldSecondary, fontWeight = FontWeight.Black)) {
                                            append("Lucky Lottery")
                                        }
                                    },
                                    fontSize = when {
                                        spec.widthDp >= 1024 -> 26.sp
                                        spec.widthDp >= 640 -> 23.sp
                                        spec.widthDp >= 380 -> 18.sp
                                        else -> 15.5.sp
                                    },
                                    lineHeight = 26.sp
                                )
                            }
                        }

                        Text(
                            text = "Pick your lucky 4-digit number between 0000 and 9999 to enter transparent jackpot pools with instant 24-hour USDT payouts.",
                            fontSize = if (spec.widthDp >= 640) 13.sp else 11.5.sp,
                            color = EarnFlowColors.TextSoft,
                            lineHeight = 18.sp
                        )

                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            StatusPill("USDT TRC-20", EarnFlowColors.Emerald.copy(alpha = 0.15f), EarnFlowColors.EmeraldBright)
                            StatusPill("18+ Players", Color.White.copy(alpha = 0.06f), EarnFlowColors.TextSoft)
                            StatusPill("95.0% Net Funding", EarnFlowColors.PurpleDrawerActive.copy(alpha = 0.2f), EarnFlowColors.PurpleSoft)
                        }
                    }
                }

                // Website CasinoLobby rule: 7/5 row split ONLY at 1280px+ (spec.heroSplit12Col)
                if (spec.heroSplit12Col) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(24.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Box(modifier = Modifier.weight(7f)) { heroLeftInfo() }
                        Box(modifier = Modifier.weight(5f)) { heroStatsPair() }
                    }
                } else {
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        heroLeftInfo()
                        heroStatsPair()
                    }
                }
            }
        }

        // 2. AVAILABLE POOL SECTION (Exact CasinoLobby.tsx lines 225-320)
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(modifier = Modifier.size(8.dp).clip(CircleShape).background(EarnFlowColors.EmeraldBright))
                    Text(
                        text = "Available Pool",
                        fontSize = if (spec.widthDp >= 1024) 20.sp else 17.sp,
                        fontWeight = FontWeight.ExtraBold,
                        color = Color.White
                    )
                }
                StatusPill(
                    text = "$visibleLobbyEventsCount Active ${if (visibleLobbyEventsCount == 1) "Pool" else "Pools"}",
                    containerColor = EarnFlowColors.SurfaceElevated,
                    contentColor = Color(0xFFFCD34D)
                )
            }
            Text(
                text = "Select any active or upcoming Four Digit Lottery pool to enter the live room.",
                fontSize = 11.5.sp,
                color = EarnFlowColors.TextMuted
            )
            HorizontalDivider(color = EarnFlowColors.BorderSubtle)

            if (normalPools.isEmpty() && (!isVipUser || vipPools.isEmpty())) {
                EarnFlowCard {
                    Column(
                        modifier = Modifier.fillMaxWidth().padding(vertical = 12.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text("No Active Pools Live Right Now", fontWeight = FontWeight.Bold, color = Color.White, fontSize = 14.sp)
                        Text("Check Official Results or pull refresh for newly deployed rounds.", fontSize = 12.sp, color = EarnFlowColors.TextMuted)
                        OutlinedButton(onClick = onViewResults, border = BorderStroke(1.dp, EarnFlowColors.GoldBorder)) {
                            Text("View Official Results", color = EarnFlowColors.GoldSecondary, fontSize = 11.5.sp, fontWeight = FontWeight.Bold)
                        }
                    }
                }
            } else {
                if (normalPools.isNotEmpty()) {
                    ResponsiveGrid(items = normalPools) { evt ->
                        WebsiteLotteryCard(
                            event = evt,
                            nowMs = state.currentTimeMs,
                            mode = "available",
                            isUserVip = isVipUser,
                            onAction = { onEnterEvent(evt) },
                            onUpgradeVip = onOpenVip
                        )
                    }
                }

                // VIP Exclusive Events section matching CasinoLobby.tsx lines 275-318
                if (vipPools.isNotEmpty() && isVipUser) {
                    Surface(
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(18.dp),
                        color = EarnFlowColors.GoldAmber500.copy(alpha = 0.06f),
                        border = BorderStroke(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.3f))
                    ) {
                        Column(
                            modifier = Modifier.padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text("VIP EXCLUSIVE EVENTS", fontSize = 12.sp, fontWeight = FontWeight.ExtraBold, color = EarnFlowColors.GoldSecondary)
                                StatusPill("VIP Access Unlocked", EarnFlowColors.GoldAmber500.copy(alpha = 0.16f), EarnFlowColors.GoldSecondary)
                            }
                            ResponsiveGrid(items = vipPools) { evt ->
                                WebsiteLotteryCard(
                                    event = evt,
                                    nowMs = state.currentTimeMs,
                                    mode = "available",
                                    isUserVip = true,
                                    onAction = { onEnterEvent(evt) },
                                    onUpgradeVip = onOpenVip
                                )
                            }
                        }
                    }
                }
            }
        }

        // Website Public Footer (Footer.tsx)
        WebsiteFooterCard(onSelectTab = onNavigateTab)
    }
}

@Composable
fun WebsiteLotteryCard(
    event: LotteryEvent,
    nowMs: Long,
    mode: String = "available",
    isUserVip: Boolean,
    onAction: () -> Unit,
    onUpgradeVip: () -> Unit = {}
) {
    val isCompleted = mode == "result" || event.isFinalized || !event.winningDigits.isNullOrBlank()
    val lockedVip = !isCompleted && event.isVipOnly && !isUserVip

    EarnFlowCard(
        containerColor = if (isCompleted) Color(0xFF0E131F) else EarnFlowColors.SurfaceCard,
        borderColor = if (isCompleted) EarnFlowColors.BorderSlate else EarnFlowColors.GoldAmber500.copy(alpha = 0.35f)
    ) {
        // Strictly Single Horizontal Row (LotteryCard.tsx lines 152-201)
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically, modifier = Modifier.weight(1f)) {
                if (!isCompleted) {
                    StatusPill(
                        text = if (event.isPaused) "PAUSED" else "● LIVE ${EarnFlowFormatters.countdown(event.drawTime, nowMs)}",
                        containerColor = EarnFlowColors.Emerald.copy(alpha = 0.14f),
                        contentColor = if (event.isPaused) EarnFlowColors.Danger else EarnFlowColors.EmeraldBright
                    )
                } else {
                    StatusPill(
                        text = if (event.resolvedWinningCodes.isNotEmpty()) "✓ OFFICIAL" else "PENDING",
                        containerColor = EarnFlowColors.Emerald.copy(alpha = 0.14f),
                        contentColor = EarnFlowColors.EmeraldBright
                    )
                }
                StatusPill(
                    text = if (event.isVipOnly) "VIP" else "NORMAL",
                    containerColor = if (event.isVipOnly) EarnFlowColors.GoldAmber500.copy(alpha = 0.2f) else Color(0xFF1E293B),
                    contentColor = if (event.isVipOnly) EarnFlowColors.GoldSecondary else EarnFlowColors.TextSoft
                )
            }
            Text(
                text = "#${event.id.replace("evt-", "").replace("evt_", "").uppercase(Locale.US).take(8)}",
                fontFamily = FontFamily.Monospace,
                fontSize = 10.sp,
                fontWeight = FontWeight.Bold,
                color = EarnFlowColors.GoldSecondary
            )
        }

        Spacer(Modifier.height(10.dp))
        Text(
            text = event.title,
            fontSize = 15.5.sp,
            fontWeight = FontWeight.ExtraBold,
            color = Color.White,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        Spacer(Modifier.height(10.dp))

        // Prize Pool Recessed Card (#090D16 - LotteryCard.tsx lines 209-229)
        Surface(
            color = EarnFlowColors.SurfaceRecessed,
            shape = RoundedCornerShape(12.dp),
            border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(modifier = Modifier.padding(11.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text("JACKPOT POOL", fontSize = 9.5.sp, fontWeight = FontWeight.Bold, color = EarnFlowColors.GoldSecondary)
                    Text("USDT (TRC-20)", fontSize = 9.5.sp, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.SemiBold, color = EarnFlowColors.EmeraldBright)
                }
                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                    Text(
                        text = String.format(Locale.US, "%,.0f", event.poolPrize),
                        fontSize = 20.sp,
                        fontWeight = FontWeight.Black,
                        color = EarnFlowColors.GoldPrimary
                    )
                    Text("USDT", fontSize = 11.5.sp, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, color = EarnFlowColors.GoldSecondary, modifier = Modifier.padding(bottom = 2.dp))
                }
            }
        }

        Spacer(Modifier.height(8.dp))

        // 2-Column Metrics Row (#0B0F19 - LotteryCard.tsx lines 232-252)
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Surface(
                modifier = Modifier.weight(1f),
                color = EarnFlowColors.Background,
                shape = RoundedCornerShape(10.dp),
                border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle)
            ) {
                Column(modifier = Modifier.padding(9.dp)) {
                    Text("Ticket Price", fontSize = 9.5.sp, color = EarnFlowColors.TextMuted)
                    Text("${event.ticketPrice} USDT", fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, fontSize = 12.sp, color = Color.White)
                }
            }
            Surface(
                modifier = Modifier.weight(1f),
                color = EarnFlowColors.Background,
                shape = RoundedCornerShape(10.dp),
                border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle)
            ) {
                Column(modifier = Modifier.padding(9.dp)) {
                    Text(if (isCompleted) "Total Entries" else "Tickets Sold", fontSize = 9.5.sp, color = EarnFlowColors.TextMuted)
                    Text("${event.ticketsSold}", fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, fontSize = 12.sp, color = Color.White)
                }
            }
        }

        if (isCompleted && event.resolvedWinningCodes.isNotEmpty()) {
            Spacer(Modifier.height(10.dp))
            Surface(
                color = EarnFlowColors.GoldAmber500.copy(alpha = 0.09f),
                shape = RoundedCornerShape(12.dp),
                border = BorderStroke(1.dp, EarnFlowColors.GoldBorder),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    modifier = Modifier.padding(10.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text(
                        "OFFICIAL WINNING COMBINATION",
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Bold,
                        color = EarnFlowColors.EmeraldBright
                    )
                    val firstCode = event.resolvedWinningCodes.first()
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        firstCode.forEach { d ->
                            Box(
                                modifier = Modifier
                                    .size(30.dp)
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(EarnFlowColors.Background)
                                    .border(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.75f), RoundedCornerShape(8.dp)),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(d.toString(), fontWeight = FontWeight.Black, fontSize = 14.sp, color = EarnFlowColors.GoldPrimary)
                            }
                        }
                    }
                }
            }
        }

        Spacer(Modifier.height(12.dp))
        when {
            isCompleted -> {
                OutlinedButton(
                    onClick = onAction,
                    modifier = Modifier.fillMaxWidth().height(42.dp),
                    shape = RoundedCornerShape(12.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.4f)),
                    colors = ButtonDefaults.outlinedButtonColors(
                        containerColor = EarnFlowColors.SurfaceElevated,
                        contentColor = Color(0xFFFCD34D)
                    )
                ) {
                    Icon(Icons.Default.EmojiEvents, contentDescription = null, modifier = Modifier.size(15.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("Show Result", fontSize = 12.sp, fontWeight = FontWeight.ExtraBold)
                }
            }
            lockedVip -> {
                OutlinedButton(
                    onClick = onUpgradeVip,
                    modifier = Modifier.fillMaxWidth().height(42.dp),
                    shape = RoundedCornerShape(12.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.4f)),
                    colors = ButtonDefaults.outlinedButtonColors(containerColor = Color(0xFF161B2B), contentColor = Color(0xFFFCD34D))
                ) {
                    Icon(Icons.Default.Lock, contentDescription = null, modifier = Modifier.size(14.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("VIP Required • Upgrade", fontSize = 12.sp, fontWeight = FontWeight.ExtraBold)
                }
            }
            else -> {
                Button(
                    onClick = onAction,
                    enabled = !event.isPaused,
                    modifier = Modifier.fillMaxWidth().height(42.dp),
                    shape = RoundedCornerShape(12.dp),
                    colors = ButtonDefaults.buttonColors(
                        containerColor = EarnFlowColors.GoldAmber500,
                        contentColor = Color.Black,
                        disabledContainerColor = EarnFlowColors.SurfaceElevated,
                        disabledContentColor = EarnFlowColors.TextMuted
                    )
                ) {
                    Icon(Icons.Default.PlayArrow, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(4.dp))
                    Text(
                        if (event.isPaused) "Pool Paused" else "Enter Room",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.ExtraBold
                    )
                    if (!event.isPaused) {
                        Spacer(Modifier.width(4.dp))
                        Icon(Icons.AutoMirrored.Filled.ArrowForward, contentDescription = null, modifier = Modifier.size(14.dp))
                    }
                }
            }
        }
    }
}

@Composable
fun WebsiteFooterCard(onSelectTab: (String) -> Unit) {
    Surface(
        color = EarnFlowColors.SurfaceDark,
        shape = RoundedCornerShape(16.dp),
        border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(
                    modifier = Modifier
                        .size(28.dp)
                        .clip(CircleShape)
                        .border(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.5f), CircleShape)
                ) {
                    Image(
                        painter = painterResource(id = R.drawable.earnflow_logo),
                        contentDescription = "EarnFlow.in",
                        modifier = Modifier.fillMaxSize(),
                        contentScale = ContentScale.Crop
                    )
                }
                Text(
                    text = buildAnnotatedString {
                        withStyle(SpanStyle(color = Color.White, fontWeight = FontWeight.Black)) { append("EarnFlow") }
                        withStyle(SpanStyle(color = EarnFlowColors.GoldSecondary, fontWeight = FontWeight.Black)) { append(".in") }
                    },
                    fontSize = 15.sp
                )
            }
            Text(
                "EarnFlow.in is an online Four-Digit Lottery platform offering transparent 0000–9999 lucky draws with instant USDT (TRC-20) wallet settlements and 24-hour payouts.",
                fontSize = 11.sp,
                color = EarnFlowColors.TextMuted
            )
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                Text(
                    "Results",
                    fontSize = 11.sp,
                    color = EarnFlowColors.GoldSecondary,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clickable { onSelectTab("results") }
                )
                Text(
                    "Support",
                    fontSize = 11.sp,
                    color = EarnFlowColors.GoldSecondary,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clickable { onSelectTab("profile") }
                )
                Text(
                    "VIP Plans",
                    fontSize = 11.sp,
                    color = EarnFlowColors.GoldSecondary,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clickable { onSelectTab("vip-membership") }
                )
            }
            HorizontalDivider(color = EarnFlowColors.BorderSubtle)
            Text(
                "© 2026 EarnFlow.in • 18+ Play Responsibly • USDT TRC-20 Settlements",
                fontSize = 10.sp,
                color = EarnFlowColors.TextMuted
            )
        }
    }
}

@Composable
fun MyTicketsScreen(
    state: UserUiState,
    contentPadding: PaddingValues,
    onExplorePools: () -> Unit
) {
    val spec = LocalResponsiveSpec.current
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("My Lottery Tickets (${state.tickets.size})", fontSize = 19.sp, fontWeight = FontWeight.Black, color = Color.White)
        if (state.tickets.isEmpty()) {
            EarnFlowCard {
                Column(
                    modifier = Modifier.fillMaxWidth().padding(vertical = 12.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Text("You have not purchased any lottery tickets yet.", color = EarnFlowColors.TextMuted, fontSize = 13.sp)
                    GoldActionButton(text = "Explore Active Pools", onClick = onExplorePools)
                }
            }
        } else {
            ResponsiveGrid(items = state.tickets) { t ->
                val isWon = t.status.equals("won", ignoreCase = true) || t.wonAmount > 0
                EarnFlowCard(borderColor = if (isWon) EarnFlowColors.Emerald.copy(alpha = 0.5f) else EarnFlowColors.BorderSubtle) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                            t.ticketNumber.forEach { d ->
                                Box(
                                    modifier = Modifier
                                        .size(28.dp)
                                        .clip(RoundedCornerShape(7.dp))
                                        .background(EarnFlowColors.BaseWell)
                                        .border(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.45f), RoundedCornerShape(7.dp)),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(d.toString(), fontWeight = FontWeight.Black, fontSize = 14.sp, color = EarnFlowColors.GoldPrimary)
                                }
                            }
                        }
                        StatusPill(
                            text = if (isWon) "WON +${EarnFlowFormatters.usdt(t.wonAmount)}" else t.status.uppercase(Locale.US),
                            containerColor = if (isWon) EarnFlowColors.Emerald.copy(alpha = 0.16f) else EarnFlowColors.SurfaceElevated,
                            contentColor = if (isWon) EarnFlowColors.EmeraldBright else EarnFlowColors.TextMuted
                        )
                    }
                    Spacer(Modifier.height(8.dp))
                    Text(t.eventTitle ?: "Four-Digit Lottery Pool", fontWeight = FontWeight.Bold, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("Stake Paid: ${EarnFlowFormatters.usdt(t.price)}", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                }
            }
        }
    }
}

@Composable
fun ResultsScreen(state: UserUiState, contentPadding: PaddingValues) {
    val spec = LocalResponsiveSpec.current
    val declared = remember(state.events) {
        state.events.filter {
            !it.isDeleted &&
                (it.status.equals("completed", ignoreCase = true) || it.status.equals("settled", ignoreCase = true) || it.isFinalized) &&
                it.resolvedWinningCodes.isNotEmpty()
        }
    }
    var detailEvent by remember { mutableStateOf<LotteryEvent?>(null) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            Text("Four Digit Lottery Results", fontSize = 19.sp, fontWeight = FontWeight.Black, color = Color.White)
            StatusPill("Official Records (${declared.size})", EarnFlowColors.Emerald.copy(alpha = 0.15f), EarnFlowColors.EmeraldBright)
        }
        if (declared.isEmpty()) {
            EarnFlowCard {
                Text(
                    "No published official results currently visible.",
                    color = EarnFlowColors.TextMuted,
                    fontSize = 13.sp
                )
            }
        } else {
            ResponsiveGrid(items = declared) { evt ->
                WebsiteLotteryCard(
                    event = evt,
                    nowMs = state.currentTimeMs,
                    mode = "result",
                    isUserVip = state.profile?.isEffectiveVip == true,
                    onAction = { detailEvent = evt }
                )
            }
        }
    }

    detailEvent?.let { ev ->
        AlertDialog(
            onDismissRequest = { detailEvent = null },
            containerColor = EarnFlowColors.SurfaceModal,
            title = { Text(ev.title, fontWeight = FontWeight.Black, color = Color.White) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Winning Combination(s):", fontSize = 12.sp, color = EarnFlowColors.TextMuted)
                    Text(
                        ev.resolvedWinningCodes.joinToString("  •  "),
                        fontFamily = FontFamily.Monospace,
                        fontWeight = FontWeight.Black,
                        fontSize = 22.sp,
                        color = EarnFlowColors.GoldPrimary
                    )
                    Text("Total Jackpot Pool: ${EarnFlowFormatters.usdt(ev.poolPrize)}", fontSize = 12.sp, color = EarnFlowColors.EmeraldBright)
                    Text("Total Ticket Entries: ${ev.ticketsSold}", fontSize = 12.sp, color = Color.White)
                    if (!ev.sha256Seed.isNullOrBlank()) {
                        Text("SHA-256 Seed Hash:\n${ev.sha256Seed}", fontSize = 10.sp, fontFamily = FontFamily.Monospace, color = EarnFlowColors.TextMuted)
                    }
                    if (!ev.revealedSeed.isNullOrBlank()) {
                        Text("Revealed Seed:\n${ev.revealedSeed}", fontSize = 10.sp, fontFamily = FontFamily.Monospace, color = EarnFlowColors.EmeraldBright)
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { detailEvent = null }) { Text("Close", color = EarnFlowColors.GoldSecondary) }
            }
        )
    }
}

@Composable
fun WalletScreen(
    state: UserUiState,
    contentPadding: PaddingValues,
    onCreateDeposit: (Double) -> Unit,
    onRequestWithdrawal: (Double, String) -> Unit,
    onOpenTransactionHistory: () -> Unit
) {
    val spec = LocalResponsiveSpec.current
    val context = LocalContext.current
    var depositAmount by remember { mutableStateOf("50") }
    var withdrawAmount by remember { mutableStateOf("") }
    var trc20Address by remember(state.profile?.trc20Address) {
        mutableStateOf(state.profile?.trc20Address.orEmpty())
    }

    val pendingAmt = state.withdrawals.filter { it.status == "pending" || it.status == "processing" }.sumOf { it.amount }
    val parsedW = withdrawAmount.toDoubleOrNull() ?: 0.0
    val netW = (parsedW - 1.0).coerceAtLeast(0.0)

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        // Section A: 4 Responsive Wallet Summary Cards (WalletView.tsx line 265: 1 / 2 at 360px / 4 at 1280px)
        ResponsiveGrid(
            items = listOf(
                Triple("Available USDT Balance", EarnFlowFormatters.usdt(state.wallet.balance), EarnFlowColors.PurpleSoft),
                Triple("Total Won Prizes", EarnFlowFormatters.usdt(state.wallet.lifetimeWon), EarnFlowColors.EmeraldBright),
                Triple("Pending 24H Withdrawal", EarnFlowFormatters.usdt(pendingAmt), EarnFlowColors.GoldSecondary),
                Triple("Settlement Network", state.wallet.address.ifBlank { "TRC-20 Vault" }, EarnFlowColors.Cyan)
            ),
            overrideColumns = spec.walletSummaryColumns
        ) { (label, valStr, accent) ->
            EarnFlowCard(containerColor = EarnFlowColors.SurfaceCard, borderColor = accent.copy(alpha = 0.32f)) {
                Text(label.uppercase(Locale.US), fontSize = 10.sp, fontWeight = FontWeight.Bold, color = EarnFlowColors.TextMuted, maxLines = 1)
                Spacer(Modifier.height(6.dp))
                Text(valStr, fontSize = 16.sp, fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace, color = accent, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (label == "Settlement Network" && state.wallet.address.isNotBlank()) {
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "Copy Address",
                        fontSize = 10.5.sp,
                        color = EarnFlowColors.GoldSecondary,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.clickable { copyToClipboard(context, "TRC-20 Address", state.wallet.address) }
                    )
                }
            }
        }

        // Sections B & C: Deposit & Withdraw (2 columns at 1024px+, stacked < 1024px)
        ResponsiveGrid(
            items = listOf("deposit", "withdraw"),
            overrideColumns = if (spec.widthDp >= 1024) 2 else 1
        ) { cardType ->
            if (cardType == "deposit") {
                EarnFlowCard {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Column {
                            Text("Deposit Funds", fontWeight = FontWeight.ExtraBold, fontSize = 17.sp, color = Color.White)
                            Text("USDT (TRON TRC-20) automated settlement", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                        }
                        StatusPill("0% Fee", EarnFlowColors.Emerald.copy(alpha = 0.14f), EarnFlowColors.EmeraldBright)
                    }
                    Spacer(Modifier.height(10.dp))
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf(20, 50, 100, 250, 500).forEach { amt ->
                            Surface(
                                modifier = Modifier
                                    .weight(1f)
                                    .clip(RoundedCornerShape(8.dp))
                                    .clickable { depositAmount = amt.toString() },
                                color = if (depositAmount == amt.toString()) EarnFlowColors.GoldAmber500.copy(alpha = 0.2f) else EarnFlowColors.BaseWell,
                                shape = RoundedCornerShape(8.dp),
                                border = BorderStroke(
                                    1.dp,
                                    if (depositAmount == amt.toString()) EarnFlowColors.GoldSecondary else EarnFlowColors.BorderSubtle
                                )
                            ) {
                                Text(
                                    "$$amt",
                                    fontSize = 10.5.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = Color.White,
                                    textAlign = TextAlign.Center,
                                    modifier = Modifier.padding(vertical = 7.dp)
                                )
                            }
                        }
                    }
                    Spacer(Modifier.height(10.dp))
                    EarnFlowInputField(
                        value = depositAmount,
                        onValueChange = { depositAmount = it },
                        label = "Deposit Amount (20 – 500 USDT)",
                        keyboardType = KeyboardType.Decimal
                    )
                    Spacer(Modifier.height(10.dp))
                    GoldActionButton(
                        text = "Create Deposit Invoice",
                        enabled = !state.isBusy,
                        onClick = { onCreateDeposit(depositAmount.toDoubleOrNull() ?: 0.0) },
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            } else {
                EarnFlowCard {
                    Text("Withdraw USDT (TRC-20)", fontWeight = FontWeight.ExtraBold, fontSize = 17.sp, color = Color.White)
                    Text("Disbursed within 24 hours • 1.00 USDT network fee", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                    Spacer(Modifier.height(10.dp))
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf(25, 50, 75, 100).forEach { pct ->
                            Surface(
                                modifier = Modifier
                                    .weight(1f)
                                    .clip(RoundedCornerShape(8.dp))
                                    .clickable {
                                        withdrawAmount = String.format(Locale.US, "%.2f", state.wallet.balance * pct / 100.0)
                                    },
                                color = EarnFlowColors.BaseWell,
                                shape = RoundedCornerShape(8.dp),
                                border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle)
                            ) {
                                Text(
                                    if (pct == 100) "MAX" else "$pct%",
                                    fontSize = 10.5.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = EarnFlowColors.GoldSecondary,
                                    textAlign = TextAlign.Center,
                                    modifier = Modifier.padding(vertical = 7.dp)
                                )
                            }
                        }
                    }
                    Spacer(Modifier.height(10.dp))
                    EarnFlowInputField(
                        value = withdrawAmount,
                        onValueChange = { withdrawAmount = it },
                        label = "Withdrawal Amount (USDT)",
                        keyboardType = KeyboardType.Decimal
                    )
                    Spacer(Modifier.height(8.dp))
                    EarnFlowInputField(
                        value = trc20Address,
                        onValueChange = { trc20Address = it },
                        label = "Destination TRC-20 Address (Starts with T)"
                    )
                    if (parsedW > 1.0) {
                        Spacer(Modifier.height(6.dp))
                        Text(
                            "Net You Receive: ${EarnFlowFormatters.usdt(netW)}",
                            fontSize = 11.5.sp,
                            fontFamily = FontFamily.Monospace,
                            fontWeight = FontWeight.Bold,
                            color = EarnFlowColors.EmeraldBright
                        )
                    }
                    Spacer(Modifier.height(10.dp))
                    GoldActionButton(
                        text = "Request 24h Withdrawal",
                        enabled = !state.isBusy,
                        onClick = { onRequestWithdrawal(parsedW, trc20Address) },
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        }

        OutlinedButton(
            onClick = onOpenTransactionHistory,
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(12.dp),
            border = BorderStroke(1.dp, EarnFlowColors.GoldBorder)
        ) {
            Icon(Icons.Default.History, contentDescription = null, tint = EarnFlowColors.GoldSecondary, modifier = Modifier.size(16.dp))
            Spacer(Modifier.width(8.dp))
            Text("View Full Transaction History", color = EarnFlowColors.GoldSecondary, fontWeight = FontWeight.Bold, fontSize = 12.sp)
        }
    }
}

@Composable
fun RewardsScreen(
    state: UserUiState,
    contentPadding: PaddingValues,
    onClaimDaily: () -> Unit,
    onSpinWheel: () -> Unit
) {
    val spec = LocalResponsiveSpec.current
    val streakAmounts = listOf(0.10, 0.15, 0.20, 0.25, 0.30, 0.40, 1.00)
    val wheelPrizes = listOf("0.10", "0.20", "0.25", "0.50", "0.75", "1.00", "2.00", "5.00")

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        // 7-Day Streak Check-in Faucet (RewardsView.tsx)
        EarnFlowCard(borderColor = EarnFlowColors.GoldBorder) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text("7-Day Daily Check-In Streak", fontWeight = FontWeight.ExtraBold, fontSize = 16.sp, color = Color.White)
                StatusPill("Day ${state.dailyReward.streakDay}/7", EarnFlowColors.Emerald.copy(alpha = 0.16f), EarnFlowColors.EmeraldBright)
            }
            Spacer(Modifier.height(10.dp))
            ResponsiveGrid(
                items = streakAmounts.mapIndexed { idx, amt -> (idx + 1) to amt },
                overrideColumns = if (spec.widthDp >= 768) 7 else if (spec.widthDp >= 380) 4 else 2
            ) { (day, amt) ->
                val isCurrent = day == state.dailyReward.streakDay
                val isCompleted = day < state.dailyReward.streakDay
                Surface(
                    color = if (isCurrent) EarnFlowColors.GoldAmber500.copy(alpha = 0.16f) else EarnFlowColors.BaseWell,
                    shape = RoundedCornerShape(10.dp),
                    border = BorderStroke(
                        1.dp,
                        when {
                            isCurrent -> EarnFlowColors.GoldPrimary
                            isCompleted -> EarnFlowColors.Emerald.copy(alpha = 0.5f)
                            else -> EarnFlowColors.BorderSubtle
                        }
                    )
                ) {
                    Column(modifier = Modifier.padding(8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text("Day $day", fontSize = 9.5.sp, fontWeight = FontWeight.Bold, color = EarnFlowColors.TextMuted)
                        Text(
                            "$${String.format(Locale.US, "%.2f", amt)}",
                            fontSize = 12.sp,
                            fontFamily = FontFamily.Monospace,
                            fontWeight = FontWeight.Black,
                            color = if (isCompleted) EarnFlowColors.EmeraldBright else EarnFlowColors.GoldPrimary
                        )
                    }
                }
            }
            Spacer(Modifier.height(12.dp))
            GoldActionButton(
                text = if (state.dailyReward.canClaim) "Claim Daily Bonus (${EarnFlowFormatters.usdt(state.dailyReward.nextRewardAmount)})" else "Next Claim in ${state.dailyReward.secondsRemaining}s",
                enabled = state.dailyReward.canClaim && !state.isBusy,
                onClick = onClaimDaily,
                modifier = Modifier.fillMaxWidth()
            )
        }

        // Daily Lucky Wheel
        EarnFlowCard {
            Text("Daily Lucky Spin Wheel", fontWeight = FontWeight.ExtraBold, fontSize = 16.sp, color = Color.White)
            Text("8 guaranteed USDT reward segments from 0.10 to 5.00 USDT.", fontSize = 11.5.sp, color = EarnFlowColors.TextMuted)
            Spacer(Modifier.height(10.dp))
            ResponsiveGrid(
                items = wheelPrizes,
                overrideColumns = if (spec.widthDp >= 768) 4 else 2
            ) { p ->
                Surface(
                    color = EarnFlowColors.BaseWell,
                    shape = RoundedCornerShape(10.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.GoldBorder)
                ) {
                    Text(
                        text = "$p USDT",
                        fontFamily = FontFamily.Monospace,
                        fontWeight = FontWeight.Bold,
                        fontSize = 12.sp,
                        color = if (p == "5.00") EarnFlowColors.GoldPrimary else EarnFlowColors.EmeraldBright,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp)
                    )
                }
            }
            Spacer(Modifier.height(12.dp))
            GoldActionButton(
                text = if (state.isBusy) "Spinning Wheel..." else "Spin Lucky Wheel",
                enabled = !state.isBusy,
                onClick = onSpinWheel,
                modifier = Modifier.fillMaxWidth()
            )
        }
    }
}

@Composable
fun PromotionScreen(state: UserUiState, contentPadding: PaddingValues) {
    val spec = LocalResponsiveSpec.current
    val context = LocalContext.current
    val referralCode = remember(state.profile) {
        state.profile?.referralCode?.uppercase(Locale.US)
            ?: state.profile?.username?.uppercase(Locale.US)
            ?: state.profile?.id?.replace("-", "")?.take(6)?.uppercase(Locale.US)
            ?: "EARNFLOW"
    }
    val referralLink = "https://earnflow.in/?ref=$referralCode"
    val totalEarned = state.referralRewards.sumOf { it.amount }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        EarnFlowCard(borderColor = EarnFlowColors.GoldBorder) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Default.Share, contentDescription = null, tint = EarnFlowColors.GoldPrimary)
                Text("Promotions & Referral Program", fontWeight = FontWeight.Black, fontSize = 18.sp, color = Color.White)
            }
            Spacer(Modifier.height(8.dp))
            Text(
                "Share your referral link and earn lifetime USDT commissions on friend registrations, deposits, and lottery entries.",
                fontSize = 12.sp,
                color = EarnFlowColors.TextMuted
            )
            Spacer(Modifier.height(12.dp))
            Surface(
                color = EarnFlowColors.BaseWell,
                shape = RoundedCornerShape(12.dp),
                border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("YOUR REFERRAL CODE", fontSize = 9.sp, color = EarnFlowColors.TextMuted)
                        Text(referralCode, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Black, fontSize = 16.sp, color = EarnFlowColors.GoldPrimary)
                    }
                    TextButton(onClick = { copyToClipboard(context, "Referral Code", referralCode) }) {
                        Icon(Icons.Default.ContentCopy, contentDescription = null, tint = EarnFlowColors.GoldSecondary, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("Copy Code", fontSize = 11.sp, color = EarnFlowColors.GoldSecondary)
                    }
                }
            }
            Spacer(Modifier.height(8.dp))
            GoldActionButton(
                text = "Copy Invite Link ($referralLink)",
                onClick = { copyToClipboard(context, "Referral Link", referralLink) },
                modifier = Modifier.fillMaxWidth()
            )
        }

        ResponsiveGrid(
            items = listOf(
                Triple("Total Invited", "${state.referrals.size}", EarnFlowColors.Cyan),
                Triple("Commission Earned", EarnFlowFormatters.usdt(totalEarned), EarnFlowColors.EmeraldBright)
            ),
            overrideColumns = if (spec.widthDp >= 425) 2 else 1
        ) { (l, v, c) ->
            StatMetricCard(label = l, value = v, accentColor = c)
        }
    }
}

@Composable
fun VipMembershipScreen(
    state: UserUiState,
    contentPadding: PaddingValues,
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
        EarnFlowCard(borderColor = EarnFlowColors.GoldBorder) {
            Text("VIP Membership Plans", fontSize = 19.sp, fontWeight = FontWeight.Black, color = Color.White)
            Spacer(Modifier.height(4.dp))
            Text(
                text = if (state.profile?.isEffectiveVip == true) "VIP Membership ACTIVE • Unlock all VIP Exclusive Pools & Double Streak Rewards" else "Upgrade to VIP for exclusive VIP Jackpot Pools and boosted bonuses.",
                fontSize = 12.sp,
                color = if (state.profile?.isEffectiveVip == true) EarnFlowColors.EmeraldBright else EarnFlowColors.TextMuted
            )
        }
        ResponsiveGrid(items = state.vipPlans) { plan ->
            EarnFlowCard(borderColor = EarnFlowColors.GoldBorder) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    Text(plan.label, fontWeight = FontWeight.Bold, color = Color.White, fontSize = 15.sp)
                    if (plan.discountPercent > 0) {
                        StatusPill("${plan.discountPercent}% OFF", EarnFlowColors.Emerald.copy(alpha = 0.16f), EarnFlowColors.EmeraldBright)
                    }
                }
                Spacer(Modifier.height(8.dp))
                Text(EarnFlowFormatters.usdt(plan.priceUsdt), fontWeight = FontWeight.Black, fontSize = 20.sp, fontFamily = FontFamily.Monospace, color = EarnFlowColors.GoldPrimary)
                Spacer(Modifier.height(10.dp))
                GoldActionButton(
                    text = if (state.profile?.isEffectiveVip == true) "Extend VIP (${plan.months}m)" else "Activate VIP",
                    enabled = !state.isBusy,
                    onClick = { onBuyVip(plan.id) },
                    modifier = Modifier.fillMaxWidth()
                )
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
        Text("Player Leaderboard", fontSize = 19.sp, fontWeight = FontWeight.Black, color = Color.White)
        if (state.leaderboard.isEmpty()) {
            EarnFlowCard { Text("Leaderboard updates automatically as official draws settle.", color = EarnFlowColors.TextMuted, fontSize = 13.sp) }
        } else {
            ResponsiveGrid(items = state.leaderboard.take(25)) { row ->
                EarnFlowCard {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Text("@${row.username ?: "player"}", fontWeight = FontWeight.Bold, color = Color.White)
                        Text(EarnFlowFormatters.usdt(row.totalWon), fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace, color = EarnFlowColors.EmeraldBright)
                    }
                    Text("${row.totalWins} wins • ${row.totalTickets} tickets", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                }
            }
        }
    }
}

@Composable
fun TransactionHistoryScreen(state: UserUiState, contentPadding: PaddingValues) {
    val spec = LocalResponsiveSpec.current
    var tab by remember { mutableIntStateOf(0) }
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("Transaction History", fontSize = 19.sp, fontWeight = FontWeight.Black, color = Color.White)
        PrimaryTabRow(selectedTabIndex = tab, containerColor = EarnFlowColors.SurfaceDark) {
            Tab(selected = tab == 0, onClick = { tab = 0 }, text = { Text("Ledger (${state.ledger.size})", fontSize = 11.sp) })
            Tab(selected = tab == 1, onClick = { tab = 1 }, text = { Text("Deposits (${state.deposits.size})", fontSize = 11.sp) })
            Tab(selected = tab == 2, onClick = { tab = 2 }, text = { Text("Withdrawals (${state.withdrawals.size})", fontSize = 11.sp) })
        }
        when (tab) {
            0 -> if (state.ledger.isEmpty()) EarnFlowCard { Text("No ledger transactions yet.", color = EarnFlowColors.TextMuted) } else {
                ResponsiveGrid(items = state.ledger) { entry ->
                    EarnFlowCard {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            Text(entry.transactionType.uppercase(Locale.US), fontWeight = FontWeight.Bold, fontSize = 12.sp, color = Color.White)
                            Text(
                                EarnFlowFormatters.usdt(entry.amount),
                                fontFamily = FontFamily.Monospace,
                                fontWeight = FontWeight.Bold,
                                color = if (entry.amount >= 0) EarnFlowColors.EmeraldBright else EarnFlowColors.Danger
                            )
                        }
                        if (!entry.description.isNullOrBlank()) {
                            Text(entry.description!!, fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                        }
                    }
                }
            }
            1 -> if (state.deposits.isEmpty()) EarnFlowCard { Text("No deposits recorded yet.", color = EarnFlowColors.TextMuted) } else {
                ResponsiveGrid(items = state.deposits) { d ->
                    EarnFlowCard {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            Text(EarnFlowFormatters.usdt(d.amount), fontWeight = FontWeight.Bold, color = EarnFlowColors.EmeraldBright)
                            StatusPill(d.status.uppercase(Locale.US), EarnFlowColors.SurfaceElevated, EarnFlowColors.GoldSecondary)
                        }
                        Text("Network: ${d.network}", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                    }
                }
            }
            else -> if (state.withdrawals.isEmpty()) EarnFlowCard { Text("No withdrawals requested yet.", color = EarnFlowColors.TextMuted) } else {
                ResponsiveGrid(items = state.withdrawals) { w ->
                    EarnFlowCard {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            Text(EarnFlowFormatters.usdt(w.amount), fontWeight = FontWeight.Bold, color = EarnFlowColors.GoldSecondary)
                            StatusPill(w.status.uppercase(Locale.US), EarnFlowColors.SurfaceElevated, EarnFlowColors.EmeraldBright)
                        }
                        Text("To: ${w.destinationAddress}", fontSize = 11.sp, color = EarnFlowColors.TextMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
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
    onSaveUsername: (String) -> Unit,
    onSubmitSupport: (String, String) -> Unit,
    onOpenVip: () -> Unit,
    onSignOut: () -> Unit
) {
    val spec = LocalResponsiveSpec.current
    var trcInput by remember(state.profile?.trc20Address) {
        mutableStateOf(state.profile?.trc20Address.orEmpty())
    }
    var newUsernameInput by remember(state.profile?.username) {
        mutableStateOf(state.profile?.username.orEmpty())
    }
    var showUsernameEdit by remember { mutableStateOf(false) }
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
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Column {
                    Text("@${state.profile?.username ?: "Player"}", fontSize = 19.sp, fontWeight = FontWeight.Black, color = EarnFlowColors.GoldPrimary)
                    Text(state.profile?.email.orEmpty(), fontSize = 12.sp, color = EarnFlowColors.TextMuted)
                }
                StatusPill(
                    text = if (state.profile?.isEffectiveVip == true) "VIP MEMBER" else "STANDARD",
                    containerColor = EarnFlowColors.GoldAmber500.copy(alpha = 0.16f),
                    contentColor = EarnFlowColors.GoldSecondary
                )
            }
            Spacer(Modifier.height(10.dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(onClick = { showUsernameEdit = !showUsernameEdit }, modifier = Modifier.weight(1f), border = BorderStroke(1.dp, EarnFlowColors.BorderControl)) {
                    Text("Edit User ID", fontSize = 11.5.sp, color = Color.White)
                }
                OutlinedButton(onClick = onOpenVip, modifier = Modifier.weight(1f), border = BorderStroke(1.dp, EarnFlowColors.GoldBorder)) {
                    Text("VIP Membership", fontSize = 11.5.sp, color = EarnFlowColors.GoldSecondary)
                }
            }
            if (showUsernameEdit) {
                Spacer(Modifier.height(10.dp))
                EarnFlowInputField(
                    value = newUsernameInput,
                    onValueChange = { newUsernameInput = it.replace(Regex("[^a-zA-Z0-9_]"), "").take(20) },
                    label = "New Player User ID",
                    leadingIcon = Icons.Default.AlternateEmail
                )
                Spacer(Modifier.height(8.dp))
                GoldActionButton(
                    text = "Update User ID",
                    enabled = !state.isBusy && newUsernameInput.length >= 3,
                    onClick = {
                        onSaveUsername(newUsernameInput)
                        showUsernameEdit = false
                    },
                    modifier = Modifier.fillMaxWidth()
                )
            }
        }

        EarnFlowCard {
            Text("Linked TRC-20 USDT Address", fontWeight = FontWeight.Bold, color = Color.White)
            Spacer(Modifier.height(8.dp))
            EarnFlowInputField(
                value = trcInput,
                onValueChange = { trcInput = it },
                label = "TRC-20 Address (Starts with T)"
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
            Text("Contact Support Desk", fontWeight = FontWeight.Bold, color = Color.White)
            Spacer(Modifier.height(8.dp))
            EarnFlowInputField(value = subject, onValueChange = { subject = it }, label = "Subject")
            Spacer(Modifier.height(8.dp))
            EarnFlowInputField(
                value = message,
                onValueChange = { message = it },
                label = "Describe your issue",
                singleLine = false,
                minLines = 3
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
            if (state.supportTickets.isNotEmpty()) {
                Spacer(Modifier.height(12.dp))
                Text("Your Support Inquiries", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = Color.White)
                state.supportTickets.take(5).forEach { st ->
                    Spacer(Modifier.height(6.dp))
                    Surface(color = EarnFlowColors.BaseWell, shape = RoundedCornerShape(10.dp), border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle)) {
                        Column(modifier = Modifier.fillMaxWidth().padding(10.dp)) {
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                Text(st.subject, fontSize = 12.sp, fontWeight = FontWeight.Bold, color = Color.White)
                                StatusPill(st.status.uppercase(Locale.US), EarnFlowColors.SurfaceElevated, EarnFlowColors.GoldSecondary)
                            }
                            if (!st.adminReply.isNullOrBlank()) {
                                Spacer(Modifier.height(4.dp))
                                Text("Admin Reply: ${st.adminReply}", fontSize = 11.sp, color = EarnFlowColors.EmeraldBright)
                            }
                        }
                    }
                }
            }
        }

        OutlinedButton(
            onClick = onSignOut,
            modifier = Modifier.fillMaxWidth().height(46.dp),
            shape = RoundedCornerShape(12.dp),
            border = BorderStroke(1.dp, EarnFlowColors.Danger.copy(alpha = 0.4f)),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = EarnFlowColors.Danger)
        ) {
            Icon(Icons.AutoMirrored.Filled.Logout, contentDescription = null, modifier = Modifier.size(16.dp))
            Spacer(Modifier.width(8.dp))
            Text("Sign Out", fontWeight = FontWeight.Bold)
        }
    }
}
