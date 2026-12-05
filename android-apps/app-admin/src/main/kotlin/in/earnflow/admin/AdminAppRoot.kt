package `in`.earnflow.admin

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Logout
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Campaign
import androidx.compose.material.icons.filled.CardGiftcard
import androidx.compose.material.icons.filled.Casino
import androidx.compose.material.icons.filled.Chat
import androidx.compose.material.icons.filled.Dashboard
import androidx.compose.material.icons.filled.Group
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import `in`.earnflow.admin.screens.AdminAuthScreen
import `in`.earnflow.admin.screens.AdminBroadcastScreen
import `in`.earnflow.admin.screens.AdminForbiddenScreen
import `in`.earnflow.admin.screens.AdminLeaderboardScreen
import `in`.earnflow.admin.screens.AdminOverviewScreen
import `in`.earnflow.admin.screens.AdminPlatformSettingsScreen
import `in`.earnflow.admin.screens.AdminPoolsScreen
import `in`.earnflow.admin.screens.AdminReferralsScreen
import `in`.earnflow.admin.screens.AdminRewardsControlScreen
import `in`.earnflow.admin.screens.AdminSpinWheelScreen
import `in`.earnflow.admin.screens.AdminSupportScreen
import `in`.earnflow.admin.screens.AdminUsersScreen
import `in`.earnflow.admin.screens.AdminWithdrawalsScreen
import `in`.earnflow.core.ui.EarnFlowAdaptiveScaffold
import `in`.earnflow.core.ui.EarnFlowColors
import `in`.earnflow.core.ui.EarnFlowSplashScreen
import `in`.earnflow.core.ui.LocalResponsiveSpec
import `in`.earnflow.core.ui.NavItem
import `in`.earnflow.core.ui.NavigationMode
import kotlinx.coroutines.delay

@Composable
fun AdminAppRoot(viewModel: AdminViewModel) {
    val state by viewModel.state.collectAsState()
    val snackbarHostState = remember { SnackbarHostState() }
    val spec = LocalResponsiveSpec.current
    val context = LocalContext.current
    var currentRoute by remember { mutableStateOf("overview") }
    var minimumSplashElapsed by remember { mutableStateOf(false) }

    val openPublicUserSite: () -> Unit = {
        runCatching {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://earnflow.in"))
            context.startActivity(intent)
        }
    }

    LaunchedEffect(Unit) {
        delay(1050L)
        minimumSplashElapsed = true
    }

    LaunchedEffect(Unit) {
        viewModel.messages.collect { msg ->
            snackbarHostState.showSnackbar(msg)
        }
    }

    if (!minimumSplashElapsed || state.authLoading) {
        EarnFlowSplashScreen(
            logoPainter = painterResource(id = R.drawable.admin_logo),
            brandPrefix = "EarnFlow",
            brandAccent = " Admin",
            subtitle = "GOVERNANCE & TREASURY CONSOLE",
            isAdminTheme = true
        )
        return
    }

    // Strict Server-Authoritative Auth Gate matching AdminAuthGate.tsx
    if (!state.isAuthenticated) {
        AdminAuthScreen(
            isBusy = state.isBusy,
            error = state.authError,
            onSignIn = { email, pwd -> viewModel.signInAdmin(email, pwd) },
            onOpenUserSite = openPublicUserSite
        )
        return
    }

    if (!state.isAuthorizedAdmin) {
        AdminForbiddenScreen(
            usernameOrEmail = state.profile?.username ?: state.profile?.email ?: "Account",
            role = state.profile?.role ?: "user",
            onSignOut = { viewModel.signOut() }
        )
        return
    }

    val activeEventsCount = state.events.count { !it.isFinalized && it.status.equals("active", ignoreCase = true) }
    val pendingWdCount = state.withdrawals.count { it.status == "pending" || it.status == "processing" }
    val pendingSupportCount = state.supportTickets.count { it.status == "pending" }

    // Exact 11 Modules from AdminConsole.tsx lines 678-785
    val adminNavItems = remember(activeEventsCount, pendingWdCount, state.users.size, pendingSupportCount) {
        listOf(
            NavItem("overview", "Overview", Icons.Default.Dashboard, section = "Admin Modules"),
            NavItem(
                "games-management",
                "Four-Digit Lottery",
                Icons.Default.AutoAwesome,
                section = "Admin Modules",
                tag = if (activeEventsCount > 0) "$activeEventsCount Live" else "Live",
                compactCount = activeEventsCount.takeIf { it > 0 },
                badgeTone = "amber"
            ),
            NavItem(
                "withdrawals",
                "24h Withdrawals",
                Icons.Default.AccountBalanceWallet,
                section = "Admin Modules",
                tag = pendingWdCount.takeIf { it > 0 }?.toString(),
                compactCount = pendingWdCount.takeIf { it > 0 },
                badgeTone = "amber-solid"
            ),
            NavItem(
                "users",
                "User Management",
                Icons.Default.Group,
                section = "Admin Modules",
                tag = state.users.size.takeIf { it > 0 }?.toString(),
                badgeTone = "muted"
            ),
            NavItem(
                "support",
                "Support & Inquiries",
                Icons.Default.Chat,
                section = "Admin Modules",
                tag = pendingSupportCount.takeIf { it > 0 }?.toString(),
                compactCount = pendingSupportCount.takeIf { it > 0 },
                badgeTone = "red-solid"
            ),
            NavItem("notifications-broadcast", "Notification & Broadcast Center", Icons.Default.Notifications, section = "Admin Modules"),
            NavItem("referrals", "Referrals & Affiliates", Icons.Default.Share, section = "Admin Modules"),
            NavItem("spin-wheel", "Spin Wheel Control", Icons.Default.Casino, section = "Admin Modules"),
            NavItem("monthly-leaderboard", "Monthly Leaderboard", Icons.Default.Campaign, section = "Admin Modules"),
            NavItem("rewards-control", "Bonus & Daily Rewards", Icons.Default.CardGiftcard, section = "Admin Modules"),
            NavItem("settings", "Platform Settings", Icons.Default.Settings, section = "Admin Modules")
        )
    }

    val activeMeta = adminNavItems.firstOrNull { it.route == currentRoute } ?: adminNavItems.first()
    val roleBadge = if (state.isSuperAdmin) "SUPER ADMIN" else "ADMIN"

    EarnFlowAdaptiveScaffold(
        appTitle = "EarnFlow.In",
        appBadge = roleBadge,
        navItems = adminNavItems,
        currentRoute = currentRoute,
        onSelectRoute = { currentRoute = it },
        snackbarHostState = snackbarHostState,
        logoPainter = painterResource(id = R.drawable.admin_logo),
        brandPrefix = "EarnFlow",
        brandAccent = ".In",
        brandSubtitle = "Sovereign Decentralized Cryptographic Governance",
        isAdminMode = true,
        onOpenUserSite = openPublicUserSite,
        onSignOut = { viewModel.signOut() },
        topBarContainerColor = EarnFlowColors.SurfaceAdmin,
        topBarActions = {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.padding(end = spec.headerHorizontalPadding)
            ) {
                if (spec.showAdminUsernamePill) {
                    Surface(
                        color = EarnFlowColors.SurfaceElevated,
                        shape = RoundedCornerShape(10.dp),
                        border = BorderStroke(1.dp, EarnFlowColors.BorderSlate)
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 9.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp)
                        ) {
                            Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(EarnFlowColors.GoldSecondary))
                            Text(
                                text = "@${state.profile?.username ?: state.profile?.email?.substringBefore('@') ?: "admin"}",
                                fontFamily = FontFamily.Monospace,
                                fontWeight = FontWeight.Bold,
                                fontSize = 11.sp,
                                color = Color.White,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                }

                // User Site Button matching AdminConsole.tsx lines 856-865
                Surface(
                    color = EarnFlowColors.GoldAmber500.copy(alpha = 0.15f),
                    shape = RoundedCornerShape(10.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.35f)),
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .clickable(onClick = openPublicUserSite)
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 9.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        Icon(Icons.AutoMirrored.Filled.OpenInNew, contentDescription = "Open User Site", tint = Color(0xFFFCD34D), modifier = Modifier.size(14.dp))
                        if (spec.showAdminButtonLabels) {
                            Text("User Site", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Color(0xFFFCD34D))
                        }
                    }
                }

                IconButton(onClick = { viewModel.refreshAdminData() }, modifier = Modifier.size(32.dp)) {
                    Icon(Icons.Default.Refresh, contentDescription = "Refresh", tint = EarnFlowColors.TextMuted, modifier = Modifier.size(17.dp))
                }

                // Lock & Sign Out Button matching AdminConsole.tsx lines 867-876
                Surface(
                    color = EarnFlowColors.DangerContainer,
                    shape = RoundedCornerShape(10.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.Danger.copy(alpha = 0.35f)),
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .clickable { viewModel.signOut() }
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 9.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        Icon(Icons.AutoMirrored.Filled.Logout, contentDescription = "Lock & Sign Out", tint = Color(0xFFF87171), modifier = Modifier.size(14.dp))
                        if (spec.showAdminButtonLabels) {
                            Text("Lock & Sign Out", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Color(0xFFF87171))
                        }
                    }
                }
            }
        }
    ) { padding ->
        Column(modifier = Modifier.fillMaxSize()) {
            // Mobile Active Section Context Pill (< 768dp) matching AdminConsole.tsx lines 1059-1076
            if (spec.adminNavigationMode == NavigationMode.DRAWER_ONLY) {
                Surface(
                    color = EarnFlowColors.SurfaceAdmin,
                    shape = RoundedCornerShape(12.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.BorderSlate),
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = spec.horizontalPadding)
                        .padding(top = 12.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Icon(activeMeta.icon, contentDescription = null, tint = EarnFlowColors.GoldSecondary, modifier = Modifier.size(16.dp))
                            Text(activeMeta.label, fontSize = 12.sp, fontWeight = FontWeight.Bold, color = Color.White)
                        }
                        Text(
                            text = "Tap ≡ Menu to Switch",
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold,
                            color = EarnFlowColors.GoldSecondary
                        )
                    }
                }
            }

            Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                when (currentRoute) {
                    "overview" -> AdminOverviewScreen(
                        state = state,
                        contentPadding = padding,
                        onOpenPools = { currentRoute = "games-management" },
                        onOpenWithdrawals = { currentRoute = "withdrawals" }
                    )
                    "games-management" -> AdminPoolsScreen(
                        state = state,
                        contentPadding = padding,
                        onCreateEvent = { title, price, prize, minutes, cat, drawMode, winners, preset ->
                            viewModel.createEvent(title, price, prize, minutes, cat, drawMode, winners, preset)
                        },
                        onSaveDigits = { id, digits -> viewModel.saveWinningDigits(id, digits) },
                        onTogglePause = { ev -> viewModel.togglePauseEvent(ev) },
                        onExecuteDraw = { ev, digits -> viewModel.executeDraw(ev, digits) },
                        onDeleteEvent = { id -> viewModel.deleteEvent(id) }
                    )
                    "withdrawals" -> AdminWithdrawalsScreen(
                        state = state,
                        contentPadding = padding,
                        onApprove = { id, txHash -> viewModel.approveWithdrawal(id, txHash) },
                        onReject = { id, note -> viewModel.rejectWithdrawal(id, note) }
                    )
                    "users" -> AdminUsersScreen(
                        state = state,
                        contentPadding = padding,
                        onAdjustWallet = { uid, action, amt, reason -> viewModel.adjustUserWallet(uid, action, amt, reason) },
                        onToggleCategory = { uid, nextCat -> viewModel.updateUserCategory(uid, nextCat) },
                        onToggleStatus = { uid, currentStatus -> viewModel.toggleUserStatus(uid, currentStatus) },
                        onChangeRole = { uid, role -> viewModel.updateUserRole(uid, role) }
                    )
                    "support" -> AdminSupportScreen(
                        state = state,
                        contentPadding = padding,
                        onReplyTicket = { id, status, reply -> viewModel.replySupportTicket(id, status, reply) }
                    )
                    "notifications-broadcast" -> AdminBroadcastScreen(
                        state = state,
                        contentPadding = padding,
                        onSendBroadcast = { title, body, type -> viewModel.sendBroadcast(title, body, type) }
                    )
                    "referrals" -> AdminReferralsScreen(state = state, contentPadding = padding)
                    "spin-wheel" -> AdminSpinWheelScreen(state = state, contentPadding = padding)
                    "monthly-leaderboard" -> AdminLeaderboardScreen(state = state, contentPadding = padding)
                    "rewards-control" -> AdminRewardsControlScreen(state = state, contentPadding = padding)
                    "settings" -> AdminPlatformSettingsScreen(
                        state = state,
                        contentPadding = padding,
                        onSaveSettings = { fee, minW, maxW, vip, ret ->
                            viewModel.savePlatformSettings(fee, minW, maxW, vip, ret)
                        }
                    )
                }
            }
        }
    }
}
