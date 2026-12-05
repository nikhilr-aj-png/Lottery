package `in`.earnflow.admin.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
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
import `in`.earnflow.admin.AdminUiState
import `in`.earnflow.admin.R
import `in`.earnflow.core.model.AdminUserSummary
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.ui.EarnFlowCard
import `in`.earnflow.core.ui.EarnFlowColors
import `in`.earnflow.core.ui.EarnFlowFormatters
import `in`.earnflow.core.ui.GoldActionButton
import `in`.earnflow.core.ui.LocalResponsiveSpec
import `in`.earnflow.core.ui.ResponsiveGrid
import `in`.earnflow.core.ui.StatMetricCard
import `in`.earnflow.core.ui.StatusPill

@Composable
fun AdminAuthScreen(
    isBusy: Boolean,
    error: String?,
    onSignIn: (String, String) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }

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
            borderColor = EarnFlowColors.GoldBorder
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(52.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .border(
                            1.5.dp,
                            Brush.linearGradient(listOf(EarnFlowColors.GoldPrimary, EarnFlowColors.GoldAmberDeep)),
                            RoundedCornerShape(14.dp)
                        )
                        .background(EarnFlowColors.SurfaceRecessed)
                        .padding(4.dp)
                ) {
                    Image(
                        painter = painterResource(id = R.drawable.admin_logo),
                        contentDescription = "EarnFlow Admin Logo",
                        modifier = Modifier
                            .fillMaxSize()
                            .clip(RoundedCornerShape(10.dp)),
                        contentScale = ContentScale.Crop
                    )
                }
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    StatusPill(
                        text = "ADMIN & SUPER ADMIN ACCESS ONLY",
                        containerColor = EarnFlowColors.GoldSecondary.copy(alpha = 0.16f),
                        contentColor = EarnFlowColors.GoldSecondary
                    )
                    Text(
                        text = "EarnFlow Admin Console",
                        fontSize = if (spec.isUltraCompact) 18.sp else 21.sp,
                        fontWeight = FontWeight.Black,
                        color = EarnFlowColors.TextPrimary
                    )
                }
            }
            Spacer(Modifier.height(10.dp))
            Text(
                text = "Authorized governance access verified server-side via is_admin() and is_super_admin().",
                fontSize = 12.sp,
                color = EarnFlowColors.TextMuted
            )
            Spacer(Modifier.height(14.dp))

            if (!error.isNullOrBlank()) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(EarnFlowColors.DangerContainer, RoundedCornerShape(10.dp))
                        .border(1.dp, EarnFlowColors.Danger.copy(alpha = 0.45f), RoundedCornerShape(10.dp))
                        .padding(10.dp)
                ) {
                    Text(error, color = Color(0xFFFCA5A5), fontSize = 12.sp)
                }
                Spacer(Modifier.height(10.dp))
            }

            OutlinedTextField(
                value = email,
                onValueChange = { email = it },
                label = { Text("Administrator Email") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            Spacer(Modifier.height(10.dp))
            OutlinedTextField(
                value = password,
                onValueChange = { password = it },
                label = { Text("Password") },
                visualTransformation = PasswordVisualTransformation(),
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            Spacer(Modifier.height(14.dp))
            GoldActionButton(
                text = if (isBusy) "Verifying..." else "Sign In as Admin",
                enabled = !isBusy && email.isNotBlank() && password.isNotBlank(),
                onClick = { onSignIn(email, password) },
                modifier = Modifier.fillMaxWidth()
            )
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
            borderColor = EarnFlowColors.Danger.copy(alpha = 0.5f)
        ) {
            StatusPill("403 FORBIDDEN", EarnFlowColors.DangerContainer, EarnFlowColors.Danger)
            Spacer(Modifier.height(10.dp))
            Text("Admin Access Denied", fontSize = 20.sp, fontWeight = FontWeight.Black, color = EarnFlowColors.TextPrimary)
            Spacer(Modifier.height(6.dp))
            Text(
                "Account @$usernameOrEmail has role '$role'. Regular users cannot access the Admin App.",
                fontSize = 13.sp,
                color = EarnFlowColors.TextMuted
            )
            Spacer(Modifier.height(16.dp))
            Button(
                onClick = onSignOut,
                modifier = Modifier.fillMaxWidth(),
                colors = ButtonDefaults.buttonColors(containerColor = EarnFlowColors.Danger)
            ) {
                Text("Sign Out & Switch Account", fontWeight = FontWeight.Bold)
            }
        }
    }
}

@Composable
fun AdminOverviewScreen(state: AdminUiState, contentPadding: PaddingValues) {
    val spec = LocalResponsiveSpec.current
    val activePools = state.events.count { !it.isFinalized && it.status == "active" }
    val pendingWithdrawals = state.withdrawals.count { it.status == "pending" }
    val openTickets = state.supportTickets.count { it.status != "resolved" }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        ResponsiveGrid(
            items = listOf(
                Triple("Active Pools", "$activePools", EarnFlowColors.Emerald),
                Triple("Pending Withdrawals", "$pendingWithdrawals", EarnFlowColors.GoldPrimary),
                Triple("Total Users", "${state.users.size}", EarnFlowColors.Cyan),
                Triple("Open Support", "$openTickets", EarnFlowColors.Danger)
            )
        ) { (label, valStr, color) ->
            StatMetricCard(label = label, value = valStr, accentColor = color)
        }

        EarnFlowCard(borderColor = EarnFlowColors.GoldBorder) {
            Text(
                text = "Governance Session Active",
                fontWeight = FontWeight.Bold,
                fontSize = 15.sp,
                color = EarnFlowColors.TextPrimary
            )
            Spacer(Modifier.height(4.dp))
            Text(
                text = "Signed in as @${state.profile?.username ?: state.profile?.email} (${if (state.isSuperAdmin) "Super Admin" else "Admin"}) • Shared Supabase Backend",
                fontSize = 12.sp,
                color = EarnFlowColors.TextMuted
            )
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
            Text("Lottery Pools (${state.events.size})", fontWeight = FontWeight.Black, fontSize = 18.sp, color = EarnFlowColors.TextPrimary)
            GoldActionButton(text = "+ New Pool", onClick = { showCreate = true })
        }

        ResponsiveGrid(items = state.events) { event ->
            EarnFlowCard(
                borderColor = if (event.isFinalized) EarnFlowColors.BorderSubtle else EarnFlowColors.GoldBorder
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
                Text(event.title, fontWeight = FontWeight.Bold, fontSize = 16.sp, color = EarnFlowColors.TextPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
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
            containerColor = EarnFlowColors.SurfaceCard,
            title = { Text("Deploy New Lottery Pool", fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary) },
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
            containerColor = EarnFlowColors.SurfaceCard,
            title = { Text("Save Preset Winning Code", fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary) },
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
            containerColor = EarnFlowColors.SurfaceCard,
            title = { Text("Finalize Draw: ${ev.title}", fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary) },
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
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("Withdrawals Queue (${state.withdrawals.size})", fontWeight = FontWeight.Black, fontSize = 18.sp, color = EarnFlowColors.TextPrimary)
        if (state.withdrawals.isEmpty()) {
            EarnFlowCard { Text("No withdrawal requests.", color = EarnFlowColors.TextMuted) }
        } else {
            ResponsiveGrid(items = state.withdrawals) { w ->
                EarnFlowCard {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text(EarnFlowFormatters.usdt(w.amount), fontWeight = FontWeight.Black, color = EarnFlowColors.GoldPrimary)
                        StatusPill(
                            text = w.status.uppercase(),
                            containerColor = EarnFlowColors.SurfaceElevated,
                            contentColor = if (w.status == "completed") EarnFlowColors.Emerald else EarnFlowColors.GoldPrimary
                        )
                    }
                    Text("Destination: ${w.destinationAddress}", fontSize = 11.sp, color = EarnFlowColors.TextMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (w.status == "pending") {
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
        val q = query.trim().lowercase()
        if (q.isEmpty()) state.users else state.users.filter {
            (it.username ?: "").lowercase().contains(q) || (it.email ?: "").lowercase().contains(q)
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        Text("Users (${filtered.size})", fontWeight = FontWeight.Black, fontSize = 18.sp, color = EarnFlowColors.TextPrimary)
        OutlinedTextField(
            value = query,
            onValueChange = { query = it },
            label = { Text("Search by username or email") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        ResponsiveGrid(items = filtered) { u ->
            EarnFlowCard {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    Text("@${u.username ?: "user"}", fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary)
                    StatusPill(u.role.uppercase(), EarnFlowColors.SurfaceElevated, EarnFlowColors.GoldPrimary)
                }
                Text(u.email.orEmpty(), fontSize = 11.sp, color = EarnFlowColors.TextMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(4.dp))
                Text(
                    "Balance: ${EarnFlowFormatters.usdt(u.walletBalance)} • ${u.playerType?.uppercase() ?: "NORMAL"} • ${u.status.uppercase()}",
                    fontSize = 12.sp,
                    color = EarnFlowColors.Emerald
                )
                Spacer(Modifier.height(10.dp))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = { adjustTarget = u }, modifier = Modifier.weight(1f)) {
                        Text("Wallet", fontSize = 11.sp)
                    }
                    OutlinedButton(
                        onClick = { onToggleCategory(u.id, if (u.playerType == "vip") "normal" else "vip") },
                        modifier = Modifier.weight(1f)
                    ) {
                        Text(if (u.playerType == "vip") "Set Normal" else "Set VIP", fontSize = 11.sp)
                    }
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
                        ) {
                            Text("Cycle Role", fontSize = 11.sp, color = EarnFlowColors.GoldPrimary)
                        }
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
            containerColor = EarnFlowColors.SurfaceCard,
            title = { Text("Adjust Wallet: @${u.username ?: u.email}", fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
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
fun AdminOpsAndSettingsScreen(
    state: AdminUiState,
    contentPadding: PaddingValues,
    onReplyTicket: (String, String, String?) -> Unit,
    onSendBroadcast: (String, String, String) -> Unit,
    onSaveSettings: (Double, Double, Double) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    var broadcastTitle by remember { mutableStateOf("") }
    var broadcastMsg by remember { mutableStateOf("") }
    var houseFee by remember { mutableStateOf("5") }
    var minWithdrawal by remember { mutableStateOf("10") }
    var vipPrice by remember { mutableStateOf("25") }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(spec.sectionSpacing)
    ) {
        ResponsiveGrid(items = listOf("broadcast", "settings")) { panel ->
            if (panel == "broadcast") {
                EarnFlowCard {
                    Text("Broadcast Announcement", fontWeight = FontWeight.Bold, fontSize = 16.sp, color = EarnFlowColors.TextPrimary)
                    Spacer(Modifier.height(8.dp))
                    OutlinedTextField(value = broadcastTitle, onValueChange = { broadcastTitle = it }, label = { Text("Title") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    Spacer(Modifier.height(8.dp))
                    OutlinedTextField(value = broadcastMsg, onValueChange = { broadcastMsg = it }, label = { Text("Message") }, minLines = 3, modifier = Modifier.fillMaxWidth())
                    Spacer(Modifier.height(10.dp))
                    GoldActionButton(
                        text = "Send Broadcast",
                        enabled = !state.isBusy && broadcastTitle.isNotBlank() && broadcastMsg.isNotBlank(),
                        onClick = {
                            onSendBroadcast(broadcastTitle, broadcastMsg, "normal")
                            broadcastTitle = ""
                            broadcastMsg = ""
                        },
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            } else {
                EarnFlowCard {
                    Text("Platform Settings", fontWeight = FontWeight.Bold, fontSize = 16.sp, color = EarnFlowColors.TextPrimary)
                    Spacer(Modifier.height(8.dp))
                    OutlinedTextField(value = houseFee, onValueChange = { houseFee = it }, label = { Text("House Fee (%)") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true, modifier = Modifier.fillMaxWidth())
                    Spacer(Modifier.height(8.dp))
                    OutlinedTextField(value = minWithdrawal, onValueChange = { minWithdrawal = it }, label = { Text("Min Withdrawal (USDT)") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true, modifier = Modifier.fillMaxWidth())
                    Spacer(Modifier.height(8.dp))
                    OutlinedTextField(value = vipPrice, onValueChange = { vipPrice = it }, label = { Text("1-Month VIP Price (USDT)") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true, modifier = Modifier.fillMaxWidth())
                    Spacer(Modifier.height(10.dp))
                    GoldActionButton(
                        text = "Save Settings",
                        enabled = !state.isBusy,
                        onClick = {
                            onSaveSettings(
                                houseFee.toDoubleOrNull() ?: 5.0,
                                minWithdrawal.toDoubleOrNull() ?: 10.0,
                                vipPrice.toDoubleOrNull() ?: 25.0
                            )
                        },
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        }

        Text("Support Tickets (${state.supportTickets.size})", fontWeight = FontWeight.Black, fontSize = 16.sp, color = EarnFlowColors.TextPrimary)
        ResponsiveGrid(items = state.supportTickets.take(20)) { t ->
            var replyText by remember(t.id) { mutableStateOf(t.adminReply.orEmpty()) }
            EarnFlowCard {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text(t.subject, fontWeight = FontWeight.Bold, color = EarnFlowColors.TextPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                    StatusPill(t.status.uppercase(), EarnFlowColors.SurfaceElevated, EarnFlowColors.GoldPrimary)
                }
                Text("From @${t.username ?: t.email}", fontSize = 11.sp, color = EarnFlowColors.TextMuted)
                Spacer(Modifier.height(4.dp))
                Text(t.message, fontSize = 12.sp, color = EarnFlowColors.TextPrimary)
                Spacer(Modifier.height(8.dp))
                OutlinedTextField(value = replyText, onValueChange = { replyText = it }, label = { Text("Admin Reply") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                Spacer(Modifier.height(8.dp))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = { onReplyTicket(t.id, "replied", replyText) }, modifier = Modifier.weight(1f)) {
                        Text("Reply", fontSize = 11.sp)
                    }
                    GoldActionButton(text = "Resolve", onClick = { onReplyTicket(t.id, "resolved", replyText) }, modifier = Modifier.weight(1f))
                }
            }
        }
    }
}
