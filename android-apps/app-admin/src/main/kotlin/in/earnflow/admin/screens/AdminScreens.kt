package `in`.earnflow.admin.screens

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
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Mail
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Shield
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import `in`.earnflow.admin.AdminUiState
import `in`.earnflow.admin.R
import `in`.earnflow.core.model.AdminUserSummary
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.model.SupportTicket
import `in`.earnflow.core.ui.EarnFlowCard
import `in`.earnflow.core.ui.EarnFlowColors
import `in`.earnflow.core.ui.EarnFlowFormatters
import `in`.earnflow.core.ui.EarnFlowInputField
import `in`.earnflow.core.ui.GoldActionButton
import `in`.earnflow.core.ui.LocalResponsiveSpec
import `in`.earnflow.core.ui.ResponsiveGrid
import `in`.earnflow.core.ui.StatMetricCard
import `in`.earnflow.core.ui.StatusPill
import java.util.Locale

private fun copyAdminText(context: Context, label: String, text: String) {
    val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
    cm.setPrimaryClip(ClipData.newPlainText(label, text))
    Toast.makeText(context, "$label copied!", Toast.LENGTH_SHORT).show()
}

@Composable
fun AdminAuthScreen(
    isBusy: Boolean,
    error: String?,
    onSignIn: (String, String) -> Unit,
    onOpenUserSite: () -> Unit = {}
) {
    val spec = LocalResponsiveSpec.current
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var showPassword by remember { mutableStateOf(false) }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(EarnFlowColors.SurfaceDark)
            .padding(spec.horizontalPadding),
        contentAlignment = Alignment.Center
    ) {
        EarnFlowCard(
            modifier = Modifier.widthIn(max = 448.dp),
            containerColor = EarnFlowColors.SurfaceAdmin,
            borderColor = EarnFlowColors.GoldAmber500.copy(alpha = 0.3f)
        ) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(4.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(58.dp)
                        .clip(RoundedCornerShape(16.dp))
                        .border(
                            1.5.dp,
                            Brush.linearGradient(listOf(EarnFlowColors.GoldPrimary, EarnFlowColors.GoldAmberDeep)),
                            RoundedCornerShape(16.dp)
                        )
                        .background(EarnFlowColors.GoldAmber500.copy(alpha = 0.1f))
                        .padding(5.dp)
                ) {
                    Image(
                        painter = painterResource(id = R.drawable.admin_logo),
                        contentDescription = "EarnFlow Admin Logo",
                        modifier = Modifier.fillMaxSize().clip(RoundedCornerShape(12.dp)),
                        contentScale = ContentScale.Crop
                    )
                }

                StatusPill(
                    text = "AUTHORIZED ADMINS & SUPER ADMINS ONLY",
                    containerColor = EarnFlowColors.GoldAmber500.copy(alpha = 0.12f),
                    contentColor = EarnFlowColors.GoldSecondary
                )

                Text(
                    text = "EarnFlow Admin Console",
                    fontSize = if (spec.isUltraCompact) 18.sp else 21.sp,
                    fontWeight = FontWeight.Black,
                    color = Color.White
                )
                Text(
                    text = "Isolated Server-Verified Governance Application",
                    fontSize = 11.5.sp,
                    color = EarnFlowColors.TextWarmMuted
                )

                if (!error.isNullOrBlank()) {
                    Surface(
                        color = Color(0x66450A0A),
                        shape = RoundedCornerShape(12.dp),
                        border = BorderStroke(1.dp, EarnFlowColors.Danger.copy(alpha = 0.45f)),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text(
                            text = error,
                            color = Color(0xFFFCA5A5),
                            fontSize = 12.sp,
                            modifier = Modifier.padding(10.dp)
                        )
                    }
                }

                EarnFlowInputField(
                    value = email,
                    onValueChange = { email = it },
                    label = "Administrator Email",
                    placeholder = "admin@gmail.com",
                    leadingIcon = Icons.Default.Mail,
                    keyboardType = KeyboardType.Email
                )
                EarnFlowInputField(
                    value = password,
                    onValueChange = { password = it },
                    label = "Password",
                    placeholder = "••••••••",
                    leadingIcon = Icons.Default.Lock,
                    isPassword = true,
                    passwordVisible = showPassword,
                    onTogglePassword = { showPassword = !showPassword }
                )

                Surface(
                    color = Color(0x33064E3B),
                    shape = RoundedCornerShape(12.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.Emerald.copy(alpha = 0.25f)),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Row(
                        modifier = Modifier.padding(10.dp),
                        verticalAlignment = Alignment.Top,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Icon(Icons.Default.Shield, contentDescription = null, tint = EarnFlowColors.EmeraldBright, modifier = Modifier.size(16.dp))
                        Text(
                            text = "Authorization requires an authenticated Supabase session verified server-side via is_admin() / is_super_admin().",
                            fontSize = 10.sp,
                            color = EarnFlowColors.TextWarmMuted
                        )
                    }
                }

                GoldActionButton(
                    text = if (isBusy) "Verifying Server Role..." else "Sign In to Admin Console →",
                    enabled = !isBusy && email.isNotBlank() && password.isNotBlank(),
                    onClick = { onSignIn(email, password) },
                    modifier = Modifier.fillMaxWidth()
                )

                HorizontalDivider(color = EarnFlowColors.BorderSubtle)
                TextButton(onClick = onOpenUserSite) {
                    Text("Open Public User Website", fontSize = 11.5.sp, color = EarnFlowColors.TextWarmMuted)
                    Spacer(Modifier.width(4.dp))
                    Icon(Icons.AutoMirrored.Filled.OpenInNew, contentDescription = null, tint = EarnFlowColors.TextWarmMuted, modifier = Modifier.size(13.dp))
                }
            }
        }
    }
}

@Composable
fun AdminForbiddenScreen(
    usernameOrEmail: String,
    role: String,
    onSignOut: () -> Unit
) {
    val spec = LocalResponsiveSpec.current
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(EarnFlowColors.SurfaceDark)
            .padding(spec.horizontalPadding),
        contentAlignment = Alignment.Center
    ) {
        EarnFlowCard(
            modifier = Modifier.widthIn(max = 460.dp),
            containerColor = EarnFlowColors.SurfaceAdmin,
            borderColor = EarnFlowColors.Danger.copy(alpha = 0.5f)
        ) {
            StatusPill("403 FORBIDDEN", EarnFlowColors.DangerContainer, EarnFlowColors.Danger)
            Spacer(Modifier.height(10.dp))
            Text("Admin Access Denied", fontSize = 20.sp, fontWeight = FontWeight.Black, color = Color.White)
            Spacer(Modifier.height(6.dp))
            Text(
                "Account @$usernameOrEmail has role '$role'. Regular users cannot access the Admin App.",
                fontSize = 13.sp,
                color = EarnFlowColors.TextMuted
            )
            Spacer(Modifier.height(16.dp))
            Button(
                onClick = onSignOut,
                modifier = Modifier.fillMaxWidth().height(44.dp),
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(containerColor = EarnFlowColors.Danger)
            ) {
                Text("Sign Out & Switch Account", fontWeight = FontWeight.Bold)
            }
        }
    }
}

@Composable
fun AdminOverviewScreen(
    state: AdminUiState,
    contentPadding: PaddingValues,
    onOpenPools: () -> Unit = {},
    onOpenWithdrawals: () -> Unit = {}
) {
    val spec = LocalResponsiveSpec.current
    val activePools = state.events.filter { !it.isFinalized && it.status.equals("active", ignoreCase = true) }
    val totalPoolPrize = activePools.sumOf { it.poolPrize }
    val totalTicketsSold = state.events.sumOf { it.ticketsSold }
    val pendingWd = state.withdrawals.filter { it.status == "pending" || it.status == "processing" }
    val totalPendingAmt = pendingWd.sumOf { it.amount }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        // 4 KPI Cards (AdminConsole.tsx lines 1084-1142: 1 col <640, 2 cols 640..1023, 4 cols 1024+)
        ResponsiveGrid(
            items = listOf(
                Triple("ACTIVE JACKPOT POTS", EarnFlowFormatters.usdt(totalPoolPrize), "Across ${activePools.size} active pools"),
                Triple("TOTAL TICKETS SOLD", "$totalTicketsSold", "Provably fair hashed entries"),
                Triple("PENDING 24H PAYOUTS", "${pendingWd.size} (${String.format(Locale.US, "%.2f", totalPendingAmt)} USDT)", "Guaranteed 24-hour settlement"),
                Triple("REGISTERED PLAYERS", "${state.users.size}", "TRC-20 enabled profiles")
            ),
            overrideColumns = spec.adminGridColumns
        ) { (label, valStr, sub) ->
            StatMetricCard(
                label = label,
                value = valStr,
                subtext = sub,
                accentColor = when (label) {
                    "ACTIVE JACKPOT POTS" -> EarnFlowColors.GoldSecondary
                    "TOTAL TICKETS SOLD" -> EarnFlowColors.Emerald
                    "PENDING 24H PAYOUTS" -> Color(0xFFFB923C)
                    else -> EarnFlowColors.SkyBlue
                }
            )
        }

        // Cryptographic Oracle Banner matching AdminConsole.tsx lines 1145-1176
        EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin, borderColor = EarnFlowColors.GoldBorder) {
            Text("Cryptographic Oracle & Autonomous Disbursals", fontWeight = FontWeight.Bold, fontSize = 15.sp, color = Color.White)
            Spacer(Modifier.height(4.dp))
            Text(
                "Deploy new USDT pools, run 4-digit provably fair draw settling, and fulfill 24-hour withdrawals.",
                fontSize = 12.sp,
                color = EarnFlowColors.TextWarmMuted
            )
            Spacer(Modifier.height(12.dp))
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                GoldActionButton(text = "Deploy Pool", onClick = onOpenPools, modifier = Modifier.weight(1f))
                OutlinedButton(
                    onClick = onOpenWithdrawals,
                    modifier = Modifier.weight(1f).height(44.dp),
                    shape = RoundedCornerShape(12.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.BorderSlate)
                ) {
                    Text("Withdrawals (${pendingWd.size})", fontSize = 11.5.sp, color = Color.White, fontWeight = FontWeight.Bold)
                }
            }
        }

        // Active Lottery Pools Snapshot (AdminConsole.tsx lines 1179-1235)
        EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text("Active Lottery Pools Snapshot", fontWeight = FontWeight.Bold, fontSize = 14.sp, color = Color.White)
                TextButton(onClick = onOpenPools) {
                    Text("Manage All Pools →", color = EarnFlowColors.GoldSecondary, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                }
            }
            state.events.take(6).forEach { evt ->
                HorizontalDivider(color = EarnFlowColors.BorderSubtle, modifier = Modifier.padding(vertical = 8.dp))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(evt.title, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text("${evt.ticketPrice} USDT • ${evt.ticketsSold} sold", fontSize = 11.sp, fontFamily = FontFamily.Monospace, color = EarnFlowColors.TextMuted)
                    }
                    StatusPill(
                        text = evt.status.uppercase(Locale.US),
                        containerColor = if (evt.status == "active") EarnFlowColors.Emerald.copy(alpha = 0.14f) else EarnFlowColors.SurfaceElevated,
                        contentColor = if (evt.status == "active") EarnFlowColors.Emerald else EarnFlowColors.TextMuted
                    )
                }
            }
        }
    }
}

@Composable
fun AdminPoolsScreen(
    state: AdminUiState,
    contentPadding: PaddingValues,
    onCreateEvent: (String, Double, Double, Int, String, String, Int, String?) -> Unit,
    onSaveDigits: (String, String) -> Unit,
    onTogglePause: (LotteryEvent) -> Unit,
    onExecuteDraw: (LotteryEvent, String?) -> Unit,
    onDeleteEvent: (String) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    var showCreate by remember { mutableStateOf(false) }
    var drawEventTarget by remember { mutableStateOf<LotteryEvent?>(null) }
    var presetDigitsTarget by remember { mutableStateOf<LotteryEvent?>(null) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text("Four-Digit Lottery Pools (${state.events.size})", fontWeight = FontWeight.Black, fontSize = 18.sp, color = Color.White)
            GoldActionButton(text = "+ Deploy Pool", onClick = { showCreate = true })
        }

        ResponsiveGrid(items = state.events) { event ->
            EarnFlowCard(
                containerColor = EarnFlowColors.SurfaceAdmin,
                borderColor = if (event.isFinalized) EarnFlowColors.BorderSlate else EarnFlowColors.GoldBorder
            ) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    StatusPill(
                        text = if (event.isFinalized) "SETTLED" else if (event.isPaused) "PAUSED" else "ACTIVE",
                        containerColor = if (event.isFinalized) EarnFlowColors.SurfaceElevated else EarnFlowColors.Emerald.copy(alpha = 0.16f),
                        contentColor = if (event.isFinalized) EarnFlowColors.TextMuted else EarnFlowColors.Emerald
                    )
                    Text(
                        text = if (event.isFinalized) event.resolvedWinningCodes.joinToString(", ") else EarnFlowFormatters.countdown(event.drawTime, state.currentTimeMs),
                        fontFamily = FontFamily.Monospace,
                        fontWeight = FontWeight.Bold,
                        fontSize = 12.sp,
                        color = EarnFlowColors.GoldPrimary
                    )
                }
                Spacer(Modifier.height(8.dp))
                Text(event.title, fontWeight = FontWeight.Bold, fontSize = 16.sp, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    "Ticket: ${EarnFlowFormatters.usdt(event.ticketPrice)} • Pool: ${EarnFlowFormatters.usdt(event.poolPrize)} • Sold: ${event.ticketsSold}",
                    fontSize = 11.sp,
                    color = EarnFlowColors.TextMuted
                )
                if (!event.isFinalized) {
                    Spacer(Modifier.height(10.dp))
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = { presetDigitsTarget = event }, modifier = Modifier.weight(1f)) {
                            Text("Preset", fontSize = 11.sp, maxLines = 1)
                        }
                        OutlinedButton(onClick = { onTogglePause(event) }, modifier = Modifier.weight(1f)) {
                            Text(if (event.isPaused) "Resume" else "Pause", fontSize = 11.sp, maxLines = 1)
                        }
                    }
                    Spacer(Modifier.height(6.dp))
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        GoldActionButton(text = "Finalize Draw", onClick = { drawEventTarget = event }, modifier = Modifier.weight(1f))
                        OutlinedButton(onClick = { onDeleteEvent(event.id) }, modifier = Modifier.weight(1f)) {
                            Text("Archive", fontSize = 11.sp, color = EarnFlowColors.Danger)
                        }
                    }
                }
            }
        }
    }

    if (showCreate) {
        var title by remember { mutableStateOf("4-Digit Jackpot Pool") }
        var ticketPrice by remember { mutableStateOf("10") }
        var poolPrize by remember { mutableStateOf("500") }
        var durationMins by remember { mutableStateOf("60") }
        var category by remember { mutableStateOf("normal") }
        var preset by remember { mutableStateOf("") }

        AlertDialog(
            onDismissRequest = { showCreate = false },
            containerColor = EarnFlowColors.SurfaceModal,
            title = { Text("Deploy New Lottery Pool", fontWeight = FontWeight.Bold, color = Color.White) },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = title, onValueChange = { title = it }, label = { Text("Title") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = ticketPrice, onValueChange = { ticketPrice = it }, label = { Text("Ticket Price (USDT)") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = poolPrize, onValueChange = { poolPrize = it }, label = { Text("Pool Prize (USDT)") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = durationMins, onValueChange = { durationMins = it }, label = { Text("Duration (Minutes)") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true, modifier = Modifier.fillMaxWidth())
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = { category = "normal" }, modifier = Modifier.weight(1f)) {
                            Text(if (category == "normal") "✓ Normal" else "Normal", fontSize = 11.sp)
                        }
                        OutlinedButton(onClick = { category = "vip" }, modifier = Modifier.weight(1f)) {
                            Text(if (category == "vip") "✓ VIP" else "VIP", fontSize = 11.sp)
                        }
                    }
                    OutlinedTextField(value = preset, onValueChange = { preset = it.filter(Char::isDigit).take(4) }, label = { Text("Optional Preset 4-Digit Code") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true, modifier = Modifier.fillMaxWidth())
                }
            },
            confirmButton = {
                GoldActionButton(
                    text = "Deploy Pool",
                    enabled = !state.isBusy && title.isNotBlank(),
                    onClick = {
                        onCreateEvent(
                            title,
                            ticketPrice.toDoubleOrNull() ?: 10.0,
                            poolPrize.toDoubleOrNull() ?: 500.0,
                            durationMins.toIntOrNull() ?: 60,
                            category,
                            if (preset.length == 4) "preset" else "random",
                            1,
                            preset.takeIf { it.length == 4 }
                        )
                        showCreate = false
                    }
                )
            },
            dismissButton = { TextButton(onClick = { showCreate = false }) { Text("Cancel") } }
        )
    }

    presetDigitsTarget?.let { ev ->
        var digits by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { presetDigitsTarget = null },
            containerColor = EarnFlowColors.SurfaceModal,
            title = { Text("Save Preset Winning Code", fontWeight = FontWeight.Bold, color = Color.White) },
            text = {
                OutlinedTextField(
                    value = digits,
                    onValueChange = { digits = it.filter(Char::isDigit).take(4) },
                    label = { Text("4-Digit Winning Code") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            },
            confirmButton = {
                GoldActionButton(
                    text = "Save Code",
                    enabled = digits.length == 4 && !state.isBusy,
                    onClick = {
                        onSaveDigits(ev.id, digits)
                        presetDigitsTarget = null
                    }
                )
            },
            dismissButton = { TextButton(onClick = { presetDigitsTarget = null }) { Text("Cancel") } }
        )
    }

    drawEventTarget?.let { ev ->
        var digits by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { drawEventTarget = null },
            containerColor = EarnFlowColors.SurfaceModal,
            title = { Text("Finalize Draw: ${ev.title}", fontWeight = FontWeight.Bold, color = Color.White) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Leave empty for cryptographic random/preset execution, or enter 4 digits.", fontSize = 12.sp, color = EarnFlowColors.TextMuted)
                    OutlinedTextField(
                        value = digits,
                        onValueChange = { digits = it.filter(Char::isDigit).take(4) },
                        label = { Text("Optional 4-Digit Override") },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            },
            confirmButton = {
                GoldActionButton(
                    text = "Execute Draw",
                    enabled = !state.isBusy,
                    onClick = {
                        onExecuteDraw(ev, digits.takeIf { it.length == 4 })
                        drawEventTarget = null
                    }
                )
            },
            dismissButton = { TextButton(onClick = { drawEventTarget = null }) { Text("Cancel") } }
        )
    }
}

@Composable
fun AdminWithdrawalsScreen(
    state: AdminUiState,
    contentPadding: PaddingValues,
    onApprove: (String, String?) -> Unit,
    onReject: (String, String?) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    val context = LocalContext.current
    var filter by remember { mutableStateOf("all") }
    val filtered = remember(state.withdrawals, filter) {
        when (filter) {
            "pending" -> state.withdrawals.filter { it.status == "pending" || it.status == "processing" }
            "completed" -> state.withdrawals.filter { it.status == "completed" }
            else -> state.withdrawals
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("24-Hour Withdrawal Disbursal Manager", fontWeight = FontWeight.Black, fontSize = 18.sp, color = Color.White)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf("all" to "All (${state.withdrawals.size})", "pending" to "Pending", "completed" to "Completed").forEach { (k, label) ->
                Surface(
                    color = if (filter == k) EarnFlowColors.GoldAmber500 else EarnFlowColors.SurfaceDark,
                    shape = RoundedCornerShape(10.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle),
                    modifier = Modifier.clip(RoundedCornerShape(10.dp)).clickable { filter = k }
                ) {
                    Text(
                        label,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                        color = if (filter == k) Color.Black else EarnFlowColors.TextMuted,
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp)
                    )
                }
            }
        }
        if (filtered.isEmpty()) {
            EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin) { Text("No withdrawal requests matching filter.", color = EarnFlowColors.TextMuted) }
        } else {
            ResponsiveGrid(items = filtered) { w ->
                EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Text(EarnFlowFormatters.usdt(w.netDisbursal ?: w.amount), fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace, color = EarnFlowColors.GoldSecondary)
                        StatusPill(
                            text = w.status.uppercase(Locale.US),
                            containerColor = EarnFlowColors.SurfaceElevated,
                            contentColor = if (w.status == "completed") EarnFlowColors.Emerald else EarnFlowColors.GoldPrimary
                        )
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(
                        text = "TRC-20: ${w.destinationAddress}",
                        fontSize = 11.sp,
                        color = EarnFlowColors.TextMuted,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.clickable { copyAdminText(context, "TRC-20 Destination", w.destinationAddress) }
                    )
                    if (w.status == "pending" || w.status == "processing") {
                        Spacer(Modifier.height(10.dp))
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            GoldActionButton(text = "Approve", enabled = !state.isBusy, onClick = { onApprove(w.id, null) }, modifier = Modifier.weight(1f))
                            OutlinedButton(onClick = { onReject(w.id, "Rejected by admin") }, enabled = !state.isBusy, modifier = Modifier.weight(1f)) {
                                Text("Reject", color = EarnFlowColors.Danger, fontSize = 12.sp)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun AdminUsersScreen(
    state: AdminUiState,
    contentPadding: PaddingValues,
    onAdjustWallet: (String, String, Double, String) -> Unit,
    onToggleCategory: (String, String) -> Unit,
    onToggleStatus: (String, String) -> Unit,
    onChangeRole: (String, String) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    var query by remember { mutableStateOf("") }
    var adjustTarget by remember { mutableStateOf<AdminUserSummary?>(null) }

    val filtered = remember(state.users, query) {
        val q = query.trim().lowercase(Locale.US)
        if (q.isEmpty()) state.users else state.users.filter {
            (it.username ?: "").lowercase(Locale.US).contains(q) ||
                (it.email ?: "").lowercase(Locale.US).contains(q) ||
                (it.trc20Address ?: "").lowercase(Locale.US).contains(q)
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("Platform User Directory (${filtered.size})", fontWeight = FontWeight.Black, fontSize = 18.sp, color = Color.White)
        EarnFlowInputField(
            value = query,
            onValueChange = { query = it },
            label = "",
            placeholder = "Search by username, email, TRC-20...",
            leadingIcon = Icons.Default.Search
        )
        ResponsiveGrid(items = filtered) { u ->
            EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    Text("@${u.username ?: "user"}", fontWeight = FontWeight.Bold, color = Color.White)
                    StatusPill(u.role.uppercase(Locale.US), EarnFlowColors.SurfaceElevated, EarnFlowColors.GoldSecondary)
                }
                Text(u.email.orEmpty(), fontSize = 11.sp, color = EarnFlowColors.TextMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(4.dp))
                Text(
                    "Balance: ${EarnFlowFormatters.usdt(u.walletBalance)} • ${u.playerType?.uppercase(Locale.US) ?: "NORMAL"} • ${u.status.uppercase(Locale.US)}",
                    fontSize = 12.sp,
                    color = EarnFlowColors.Emerald
                )
                Spacer(Modifier.height(10.dp))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = { adjustTarget = u }, modifier = Modifier.weight(1f)) { Text("Wallet", fontSize = 11.sp) }
                    OutlinedButton(
                        onClick = { onToggleCategory(u.id, if (u.playerType == "vip") "normal" else "vip") },
                        modifier = Modifier.weight(1f)
                    ) { Text(if (u.playerType == "vip") "Set Normal" else "Set VIP", fontSize = 11.sp) }
                }
                Spacer(Modifier.height(6.dp))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = { onToggleStatus(u.id, u.status) }, modifier = Modifier.weight(1f)) {
                        Text(if (u.status == "blocked") "Unblock" else "Block", fontSize = 11.sp, color = EarnFlowColors.Danger)
                    }
                    if (state.isSuperAdmin) {
                        OutlinedButton(
                            onClick = { onChangeRole(u.id, if (u.role == "admin") "super_admin" else if (u.role == "super_admin") "user" else "admin") },
                            modifier = Modifier.weight(1f)
                        ) { Text("Cycle Role", fontSize = 11.sp, color = EarnFlowColors.GoldPrimary) }
                    }
                }
            }
        }
    }

    adjustTarget?.let { u ->
        var amount by remember { mutableStateOf("") }
        var reason by remember { mutableStateOf("Admin wallet adjustment") }
        AlertDialog(
            onDismissRequest = { adjustTarget = null },
            containerColor = EarnFlowColors.SurfaceModal,
            title = { Text("Adjust Wallet: @${u.username ?: u.email}", fontWeight = FontWeight.Bold, color = Color.White) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Current Balance: ${EarnFlowFormatters.usdt(u.walletBalance)}", fontSize = 12.sp, color = EarnFlowColors.Emerald)
                    OutlinedTextField(value = amount, onValueChange = { amount = it }, label = { Text("Amount (USDT)") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("Reason") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                }
            },
            confirmButton = {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = {
                        val amt = amount.toDoubleOrNull() ?: 0.0
                        if (amt > 0) onAdjustWallet(u.id, "deduct", amt, reason)
                        adjustTarget = null
                    }) { Text("Deduct", color = EarnFlowColors.Danger) }
                    GoldActionButton(text = "Add", onClick = {
                        val amt = amount.toDoubleOrNull() ?: 0.0
                        if (amt > 0) onAdjustWallet(u.id, "add", amt, reason)
                        adjustTarget = null
                    })
                }
            },
            dismissButton = { TextButton(onClick = { adjustTarget = null }) { Text("Cancel") } }
        )
    }
}

@Composable
fun AdminSupportScreen(
    state: AdminUiState,
    contentPadding: PaddingValues,
    onReplyTicket: (String, String, String?) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    var replyTarget by remember { mutableStateOf<SupportTicket?>(null) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("Support & Inquiries (${state.supportTickets.size})", fontWeight = FontWeight.Black, fontSize = 18.sp, color = Color.White)
        if (state.supportTickets.isEmpty()) {
            EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin) { Text("No support inquiries submitted.", color = EarnFlowColors.TextMuted) }
        } else {
            ResponsiveGrid(items = state.supportTickets) { t ->
                EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Text(t.subject, fontWeight = FontWeight.Bold, color = Color.White, modifier = Modifier.weight(1f))
                        StatusPill(t.status.uppercase(Locale.US), EarnFlowColors.SurfaceElevated, EarnFlowColors.GoldSecondary)
                    }
                    Text("@${t.username ?: "user"} • ${t.email.orEmpty()}", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                    Spacer(Modifier.height(4.dp))
                    Text(t.message, fontSize = 12.sp, color = EarnFlowColors.TextSoft)
                    if (!t.adminReply.isNullOrBlank()) {
                        Spacer(Modifier.height(4.dp))
                        Text("Reply: ${t.adminReply}", fontSize = 11.sp, color = EarnFlowColors.EmeraldBright)
                    }
                    Spacer(Modifier.height(10.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = { replyTarget = t }, modifier = Modifier.weight(1f)) { Text("Reply", fontSize = 11.sp) }
                        OutlinedButton(onClick = { onReplyTicket(t.id, "resolved", t.adminReply) }, modifier = Modifier.weight(1f)) {
                            Text("Resolve", fontSize = 11.sp, color = EarnFlowColors.EmeraldBright)
                        }
                    }
                }
            }
        }
    }

    replyTarget?.let { t ->
        var replyText by remember { mutableStateOf(t.adminReply.orEmpty()) }
        AlertDialog(
            onDismissRequest = { replyTarget = null },
            containerColor = EarnFlowColors.SurfaceModal,
            title = { Text("Reply to @${t.username ?: t.email}", fontWeight = FontWeight.Bold, color = Color.White) },
            text = {
                OutlinedTextField(value = replyText, onValueChange = { replyText = it }, label = { Text("Admin Reply") }, minLines = 3, modifier = Modifier.fillMaxWidth())
            },
            confirmButton = {
                GoldActionButton(
                    text = "Send Reply",
                    enabled = replyText.isNotBlank() && !state.isBusy,
                    onClick = {
                        onReplyTicket(t.id, "replied", replyText)
                        replyTarget = null
                    }
                )
            },
            dismissButton = { TextButton(onClick = { replyTarget = null }) { Text("Cancel") } }
        )
    }
}

@Composable
fun AdminBroadcastScreen(
    state: AdminUiState,
    contentPadding: PaddingValues,
    onSendBroadcast: (String, String, String) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    var broadcastTitle by remember { mutableStateOf("") }
    var broadcastMsg by remember { mutableStateOf("") }
    var broadcastType by remember { mutableStateOf("normal") }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("Notification & Broadcast Center", fontWeight = FontWeight.Black, fontSize = 18.sp, color = Color.White)
        EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin, borderColor = EarnFlowColors.GoldBorder) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(onClick = { broadcastType = "normal" }, modifier = Modifier.weight(1f)) {
                    Text(if (broadcastType == "normal") "✓ Normal Notice" else "Normal Notice", fontSize = 11.sp)
                }
                OutlinedButton(onClick = { broadcastType = "special" }, modifier = Modifier.weight(1f)) {
                    Text(if (broadcastType == "special") "✓ Special Broadcast" else "Special Broadcast", fontSize = 11.sp)
                }
            }
            Spacer(Modifier.height(10.dp))
            EarnFlowInputField(value = broadcastTitle, onValueChange = { broadcastTitle = it }, label = "Broadcast Title")
            Spacer(Modifier.height(8.dp))
            EarnFlowInputField(value = broadcastMsg, onValueChange = { broadcastMsg = it }, label = "Message", singleLine = false, minLines = 3)
            Spacer(Modifier.height(12.dp))
            GoldActionButton(
                text = "Publish Broadcast Now",
                enabled = !state.isBusy && broadcastTitle.isNotBlank() && broadcastMsg.isNotBlank(),
                onClick = {
                    onSendBroadcast(broadcastTitle, broadcastMsg, broadcastType)
                    broadcastTitle = ""
                    broadcastMsg = ""
                },
                modifier = Modifier.fillMaxWidth()
            )
        }

        Text("Sent History (${state.broadcasts.size})", fontWeight = FontWeight.Bold, fontSize = 15.sp, color = Color.White)
        ResponsiveGrid(items = state.broadcasts.take(12)) { b ->
            EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text(b.title, fontWeight = FontWeight.Bold, color = Color.White, modifier = Modifier.weight(1f))
                    StatusPill(b.broadcastType.uppercase(Locale.US), EarnFlowColors.SurfaceElevated, EarnFlowColors.GoldSecondary)
                }
                Spacer(Modifier.height(4.dp))
                Text(b.message, fontSize = 11.5.sp, color = EarnFlowColors.TextMuted)
            }
        }
    }
}

@Composable
fun AdminReferralsScreen(state: AdminUiState, contentPadding: PaddingValues) {
    val spec = LocalResponsiveSpec.current
    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("Referrals & Affiliates", fontWeight = FontWeight.Black, fontSize = 18.sp, color = Color.White)
        StatMetricCard(
            label = "TOTAL NETWORK REFERRALS",
            value = "${state.referrals.size}",
            subtext = "Active multi-tier USDT affiliate records synced with web",
            accentColor = EarnFlowColors.Emerald
        )
        ResponsiveGrid(items = state.referrals.take(20)) { r ->
            EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text("@${r.referredUsername ?: r.referredUserId?.take(8) ?: "player"}", fontWeight = FontWeight.Bold, color = Color.White)
                    StatusPill(r.status.uppercase(Locale.US), EarnFlowColors.Emerald.copy(alpha = 0.14f), EarnFlowColors.EmeraldBright)
                }
            }
        }
    }
}

@Composable
fun AdminSpinWheelScreen(state: AdminUiState, contentPadding: PaddingValues) {
    val spec = LocalResponsiveSpec.current
    val tiers = listOf(
        "Segment 1" to "0.10 USDT (25%)",
        "Segment 2" to "0.20 USDT (20%)",
        "Segment 3" to "0.25 USDT (18%)",
        "Segment 4" to "0.50 USDT (15%)",
        "Segment 5" to "0.75 USDT (10%)",
        "Segment 6" to "1.00 USDT (7%)",
        "Segment 7" to "2.50 USDT (3.5%)",
        "Segment 8" to "5.00 USDT (1.5%)"
    )
    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("Spin Wheel Control", fontWeight = FontWeight.Black, fontSize = 18.sp, color = Color.White)
        ResponsiveGrid(items = tiers, overrideColumns = if (spec.widthDp >= 768) 2 else 1) { (name, valStr) ->
            EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text(name, fontWeight = FontWeight.Bold, color = Color.White)
                    Text(valStr, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, color = EarnFlowColors.GoldSecondary)
                }
            }
        }
    }
}

@Composable
fun AdminLeaderboardScreen(state: AdminUiState, contentPadding: PaddingValues) {
    val spec = LocalResponsiveSpec.current
    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("Monthly Leaderboard Governance", fontWeight = FontWeight.Black, fontSize = 18.sp, color = Color.White)
        EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin, borderColor = EarnFlowColors.GoldBorder) {
            Text("Top 10 Leaderboard Prize Pool Controls", fontWeight = FontWeight.Bold, color = Color.White)
            Spacer(Modifier.height(4.dp))
            Text(
                "Total payout settlements tracked: ${state.winnerPayouts.size} winner disbursals recorded in shared database.",
                fontSize = 12.sp,
                color = EarnFlowColors.TextMuted
            )
        }
        ResponsiveGrid(items = state.winnerPayouts.take(12)) { wp ->
            EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text("@${wp.winnerUsername ?: "winner"}", fontWeight = FontWeight.Bold, color = Color.White)
                    Text(EarnFlowFormatters.usdt(wp.payoutAmount), fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, color = EarnFlowColors.Emerald)
                }
                Text("Code #${wp.winningDigits ?: "---"} • ${wp.eventTitle ?: "Draw"}", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
            }
        }
    }
}

@Composable
fun AdminRewardsControlScreen(state: AdminUiState, contentPadding: PaddingValues) {
    val spec = LocalResponsiveSpec.current
    val days = listOf("Day 1: 0.10 USDT", "Day 2: 0.15 USDT", "Day 3: 0.20 USDT", "Day 4: 0.25 USDT", "Day 5: 0.30 USDT", "Day 6: 0.40 USDT", "Day 7: 1.00 USDT")
    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("Bonus & Daily Rewards", fontWeight = FontWeight.Black, fontSize = 18.sp, color = Color.White)
        EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin, borderColor = EarnFlowColors.GoldBorder) {
            Text("7-Day Consecutive Login Streak Tiers (VIP = 2x)", fontWeight = FontWeight.Bold, color = Color.White)
            Spacer(Modifier.height(8.dp))
            days.forEach { d ->
                Text("• $d", fontSize = 12.sp, fontFamily = FontFamily.Monospace, color = EarnFlowColors.EmeraldBright)
            }
        }
    }
}

@Composable
fun AdminPlatformSettingsScreen(
    state: AdminUiState,
    contentPadding: PaddingValues,
    onSaveSettings: (Double, Double, Double, Double, Double) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    var houseFee by remember(state.houseFeePercent) { mutableStateOf(state.houseFeePercent.toString()) }
    var minWd by remember(state.minWithdrawal) { mutableStateOf(state.minWithdrawal.toString()) }
    var maxWd by remember(state.maxWithdrawal) { mutableStateOf(state.maxWithdrawal.toString()) }
    var vipPrice by remember(state.vipPrice1Month) { mutableStateOf(state.vipPrice1Month.toString()) }
    var retentionHours by remember(state.resultsRetentionHours) { mutableStateOf(state.resultsRetentionHours.toString()) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("Platform Settings", fontWeight = FontWeight.Black, fontSize = 18.sp, color = Color.White)
        EarnFlowCard(containerColor = EarnFlowColors.SurfaceAdmin, borderColor = EarnFlowColors.GoldBorder) {
            EarnFlowInputField(value = minWd, onValueChange = { minWd = it }, label = "Minimum Withdrawal Limit (USDT)", keyboardType = KeyboardType.Decimal)
            Spacer(Modifier.height(10.dp))
            EarnFlowInputField(value = maxWd, onValueChange = { maxWd = it }, label = "Maximum Single Withdrawal (USDT)", keyboardType = KeyboardType.Decimal)
            Spacer(Modifier.height(10.dp))
            EarnFlowInputField(value = houseFee, onValueChange = { houseFee = it }, label = "Platform House Charge (%)", keyboardType = KeyboardType.Decimal)
            Spacer(Modifier.height(10.dp))
            EarnFlowInputField(value = vipPrice, onValueChange = { vipPrice = it }, label = "1-Month VIP Base Price (USDT)", keyboardType = KeyboardType.Decimal)
            Spacer(Modifier.height(10.dp))
            EarnFlowInputField(value = retentionHours, onValueChange = { retentionHours = it }, label = "Lottery Results Retention Hours", keyboardType = KeyboardType.Decimal)
            Spacer(Modifier.height(14.dp))
            GoldActionButton(
                text = if (state.isBusy) "Saving..." else "Save Platform Settings",
                enabled = !state.isBusy,
                onClick = {
                    onSaveSettings(
                        houseFee.toDoubleOrNull() ?: 5.0,
                        minWd.toDoubleOrNull() ?: 5.0,
                        maxWd.toDoubleOrNull() ?: 10000.0,
                        vipPrice.toDoubleOrNull() ?: 25.0,
                        retentionHours.toDoubleOrNull() ?: 1.0
                    )
                },
                modifier = Modifier.fillMaxWidth()
            )
        }
    }
}
