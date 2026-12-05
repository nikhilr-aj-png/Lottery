package `in`.earnflow.admin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material.icons.filled.Dashboard
import androidx.compose.material.icons.filled.Group
import androidx.compose.material.icons.filled.Logout
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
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
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import `in`.earnflow.admin.screens.AdminAuthScreen
import `in`.earnflow.admin.screens.AdminForbiddenScreen
import `in`.earnflow.admin.screens.AdminOpsAndSettingsScreen
import `in`.earnflow.admin.screens.AdminOverviewScreen
import `in`.earnflow.admin.screens.AdminPoolsScreen
import `in`.earnflow.admin.screens.AdminUsersScreen
import `in`.earnflow.admin.screens.AdminWithdrawalsScreen
import `in`.earnflow.core.ui.EarnFlowAdaptiveScaffold
import `in`.earnflow.core.ui.EarnFlowColors
import `in`.earnflow.core.ui.EarnFlowSplashScreen
import `in`.earnflow.core.ui.LocalResponsiveSpec
import `in`.earnflow.core.ui.NavItem
import kotlinx.coroutines.delay

@Composable
fun AdminAppRoot(viewModel: AdminViewModel) {
    val state by viewModel.state.collectAsState()
    val snackbarHostState = remember { SnackbarHostState() }
    val spec = LocalResponsiveSpec.current
    var currentRoute by remember { mutableStateOf("overview") }
    var minimumSplashElapsed by remember { mutableStateOf(false) }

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

    // Strict authentication & role-based authorization gate
    if (!state.isAuthenticated) {
        AdminAuthScreen(
            isBusy = state.isBusy,
            error = state.authError,
            onSignIn = { email, pwd -> viewModel.signInAdmin(email, pwd) }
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

    val navItems = remember {
        listOf(
            NavItem("overview", "Overview", Icons.Default.Dashboard, section = "Control Center"),
            NavItem("pools", "Pools & Draws", Icons.Default.ConfirmationNumber, section = "Control Center"),
            NavItem("withdrawals", "Payouts", Icons.Default.AccountBalanceWallet, section = "Control Center"),
            NavItem("users", "Users & Roles", Icons.Default.Group, section = "Governance"),
            NavItem("ops", "Broadcast & Setup", Icons.Default.Settings, section = "Governance")
        )
    }

    val roleBadge = if (state.isSuperAdmin) "SUPER ADMIN" else "ADMIN"

    EarnFlowAdaptiveScaffold(
        appTitle = "EarnFlow.In",
        appBadge = roleBadge,
        navItems = navItems,
        currentRoute = currentRoute,
        onSelectRoute = { currentRoute = it },
        snackbarHostState = snackbarHostState,
        logoPainter = painterResource(id = R.drawable.admin_logo),
        brandPrefix = "EarnFlow.In",
        brandAccent = " Admin",
        brandSubtitle = if (state.isSuperAdmin) "Super Admin Console" else "Admin Console",
        topBarContainerColor = EarnFlowColors.SurfaceAdmin,
        topBarActions = {
            if (!spec.isUltraCompact && spec.widthDp >= 425) {
                Surface(
                    color = EarnFlowColors.SurfaceElevated,
                    shape = RoundedCornerShape(999.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle),
                    modifier = Modifier.padding(end = 4.dp)
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(6.dp)
                                .clip(CircleShape)
                                .background(EarnFlowColors.EmeraldBright)
                        )
                        Text(
                            text = "@${state.profile?.username ?: "admin"}",
                            color = EarnFlowColors.TextSoft,
                            fontFamily = FontFamily.Monospace,
                            fontSize = 11.sp
                        )
                    }
                }
            }
            IconButton(onClick = { viewModel.refreshAdminData() }) {
                Icon(Icons.Default.Refresh, contentDescription = "Refresh", tint = EarnFlowColors.TextMuted)
            }
            IconButton(onClick = { viewModel.signOut() }) {
                Icon(Icons.Default.Logout, contentDescription = "Lock & Sign Out", tint = EarnFlowColors.Danger)
            }
        }
    ) { padding ->
        when (currentRoute) {
            "overview" -> AdminOverviewScreen(state = state, contentPadding = padding)
            "pools" -> AdminPoolsScreen(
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
            "ops" -> AdminOpsAndSettingsScreen(
                state = state,
                contentPadding = padding,
                onReplyTicket = { id, status, reply -> viewModel.replySupportTicket(id, status, reply) },
                onSendBroadcast = { title, body, type -> viewModel.sendBroadcast(title, body, type) },
                onSaveSettings = { fee, minW, vip -> viewModel.savePlatformSettings(fee, minW, vip) }
            )
        }
    }
}
