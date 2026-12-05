package `in`.earnflow.user

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.CardGiftcard
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.EventAvailable
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.WorkspacePremium
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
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
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.ui.EarnFlowAdaptiveScaffold
import `in`.earnflow.core.ui.EarnFlowColors
import `in`.earnflow.core.ui.EarnFlowSplashScreen
import `in`.earnflow.core.ui.LocalResponsiveSpec
import `in`.earnflow.core.ui.NavItem
import `in`.earnflow.user.screens.AuthDialog
import `in`.earnflow.user.screens.BuyTicketDialog
import `in`.earnflow.user.screens.LeaderboardScreen
import `in`.earnflow.user.screens.LobbyScreen
import `in`.earnflow.user.screens.NotificationsSheet
import `in`.earnflow.user.screens.ProfileAndSupportScreen
import `in`.earnflow.user.screens.ResultsViewScreen
import `in`.earnflow.user.screens.RewardsAndLeaderboardScreen
import `in`.earnflow.user.screens.TicketsAndResultsScreen
import `in`.earnflow.user.screens.WalletScreen
import java.util.Locale
import kotlinx.coroutines.delay

@Composable
fun UserAppRoot(viewModel: UserViewModel) {
    val state by viewModel.state.collectAsState()
    val snackbarHostState = remember { SnackbarHostState() }
    val spec = LocalResponsiveSpec.current

    var currentRoute by remember { mutableStateOf("lobby") }
    var showAuthDialog by remember { mutableStateOf(false) }
    var showNotifications by remember { mutableStateOf(false) }
    var selectedEventForTicket by remember { mutableStateOf<LotteryEvent?>(null) }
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

    LaunchedEffect(state.isAuthenticated) {
        if (state.isAuthenticated) {
            showAuthDialog = false
        }
    }

    if (!minimumSplashElapsed || state.authLoading) {
        EarnFlowSplashScreen(
            logoPainter = painterResource(id = R.drawable.earnflow_logo),
            brandPrefix = "EarnFlow",
            brandAccent = ".in",
            subtitle = "OFFICIAL 4-DIGIT USDT LOTTERY",
            isAdminTheme = false
        )
        return
    }

    val drawerNavItems = remember {
        listOf(
            NavItem("lobby", "Home", Icons.Default.Home, section = "Lottery"),
            NavItem("tickets", "My Ticket", Icons.Default.ConfirmationNumber, section = "Lottery"),
            NavItem("results", "Results", Icons.Default.EventAvailable, section = "Lottery"),
            NavItem("leaderboard", "Leaderboard", Icons.Default.EmojiEvents, section = "Lottery"),
            NavItem("rewards", "Daily Bonus", Icons.Default.CardGiftcard, section = "Account & Hub", tag = "FREE"),
            NavItem("wallet", "USDT Wallet", Icons.Default.AccountBalanceWallet, section = "Account & Hub"),
            NavItem("vip", "VIP Membership", Icons.Default.WorkspacePremium, section = "Account & Hub", tag = "HOT"),
            NavItem("profile", "Profile & Support", Icons.Default.Person, section = "Account & Hub")
        )
    }

    val bottomQuickItems = remember {
        listOf(
            NavItem("lobby", "Home", Icons.Default.Home),
            NavItem("tickets", "Tickets", Icons.Default.ConfirmationNumber),
            NavItem("wallet", "Wallet", Icons.Default.AccountBalanceWallet),
            NavItem("rewards", "Rewards", Icons.Default.CardGiftcard),
            NavItem("profile", "Profile", Icons.Default.Person)
        )
    }

    val unreadCount = state.notifications.count { !it.isRead && !it.isCleared }

    EarnFlowAdaptiveScaffold(
        appTitle = "EarnFlow.in",
        appBadge = "4-DIGIT USDT",
        navItems = drawerNavItems,
        bottomNavItems = bottomQuickItems,
        currentRoute = currentRoute,
        onSelectRoute = { route ->
            if (route in setOf("tickets", "wallet", "rewards", "vip", "profile") && !state.isAuthenticated) {
                showAuthDialog = true
            } else {
                currentRoute = route
            }
        },
        snackbarHostState = snackbarHostState,
        logoPainter = painterResource(id = R.drawable.earnflow_logo),
        brandPrefix = "EarnFlow",
        brandAccent = ".in",
        brandSubtitle = "Online Gaming Platform · USDT",
        topBarContainerColor = EarnFlowColors.Background,
        topBarActions = {
            if (state.isAuthenticated) {
                Surface(
                    color = EarnFlowColors.SurfaceElevated,
                    shape = RoundedCornerShape(10.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.Emerald.copy(alpha = 0.35f)),
                    modifier = Modifier
                        .padding(end = 4.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .clickable { currentRoute = "wallet" }
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = if (spec.isUltraCompact) 7.dp else 10.dp, vertical = 5.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(6.dp)
                                .clip(CircleShape)
                                .background(EarnFlowColors.EmeraldBright)
                        )
                        Text(
                            text = String.format(Locale.US, "$%.2f", state.wallet.balance),
                            color = EarnFlowColors.EmeraldBright,
                            fontFamily = FontFamily.Monospace,
                            fontWeight = FontWeight.Bold,
                            fontSize = if (spec.isUltraCompact) 11.sp else 12.sp
                        )
                    }
                }
                IconButton(onClick = { showNotifications = true }) {
                    BadgedBox(
                        badge = {
                            if (unreadCount > 0) {
                                Badge { Text("$unreadCount", fontSize = 9.sp) }
                            }
                        }
                    ) {
                        Icon(
                            Icons.Default.Notifications,
                            contentDescription = "Notifications",
                            tint = EarnFlowColors.GoldSecondary
                        )
                    }
                }
            }
            IconButton(onClick = { viewModel.refreshAll() }) {
                Icon(Icons.Default.Refresh, contentDescription = "Refresh", tint = EarnFlowColors.TextMuted)
            }
            if (!state.isAuthenticated) {
                Button(
                    onClick = { showAuthDialog = true },
                    shape = RoundedCornerShape(10.dp),
                    contentPadding = PaddingValues(horizontal = if (spec.isUltraCompact) 10.dp else 14.dp, vertical = 6.dp),
                    colors = ButtonDefaults.buttonColors(
                        containerColor = EarnFlowColors.GoldSecondary,
                        contentColor = Color(0xFF0B0E14)
                    ),
                    modifier = Modifier.padding(end = 6.dp)
                ) {
                    Text(
                        text = "Sign In",
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = if (spec.isUltraCompact) 11.sp else 12.sp
                    )
                }
            }
        }
    ) { padding ->
        when (currentRoute) {
            "lobby" -> LobbyScreen(
                state = state,
                contentPadding = padding,
                onEnterEvent = { event ->
                    if (!state.isAuthenticated) {
                        showAuthDialog = true
                    } else {
                        viewModel.loadTakenTickets(event.id)
                        selectedEventForTicket = event
                    }
                },
                onOpenAuth = { showAuthDialog = true },
                onViewResults = { currentRoute = "results" }
            )
            "tickets" -> TicketsAndResultsScreen(state = state, contentPadding = padding)
            "results" -> ResultsViewScreen(state = state, contentPadding = padding)
            "leaderboard" -> LeaderboardScreen(state = state, contentPadding = padding)
            "wallet" -> WalletScreen(
                state = state,
                contentPadding = padding,
                onCreateDeposit = { amt -> viewModel.createDeposit(amt) },
                onRequestWithdrawal = { amt, addr -> viewModel.requestWithdrawal(amt, addr) }
            )
            "rewards", "vip" -> RewardsAndLeaderboardScreen(
                state = state,
                contentPadding = padding,
                onClaimDaily = { viewModel.claimDailyBonus() },
                onSpinWheel = { viewModel.spinWheel() },
                onBuyVip = { planId -> viewModel.buyVip(planId) }
            )
            "profile" -> ProfileAndSupportScreen(
                state = state,
                contentPadding = padding,
                onSaveTrc20 = { addr -> viewModel.saveTrc20(addr) },
                onSubmitSupport = { sub, msg -> viewModel.submitSupport(sub, msg) },
                onSignOut = {
                    viewModel.signOut()
                    currentRoute = "lobby"
                }
            )
        }
    }

    if (showAuthDialog && !state.isAuthenticated) {
        AuthDialog(
            state = state,
            onDismiss = {
                viewModel.clearAuthError()
                showAuthDialog = false
            },
            onSignIn = { e, p -> viewModel.signIn(e, p) },
            onRequestSignup = { e, u, p -> viewModel.requestSignup(e, u, p) },
            onVerifySignupOtp = { code -> viewModel.verifySignupOtp(code) },
            onResendOtp = { viewModel.resendSignupOtp() },
            onResetSignup = { viewModel.resetSignupFlow() },
            onRequestRecovery = { e -> viewModel.requestPasswordReset(e) },
            onCompleteRecovery = { code, pwd ->
                viewModel.completePasswordReset(code, pwd) {
                    showAuthDialog = false
                }
            }
        )
    }

    selectedEventForTicket?.let { event ->
        BuyTicketDialog(
            event = event,
            takenNumbers = state.takenTicketsForSelected,
            walletBalance = state.wallet.balance,
            isBusy = state.isBusy,
            onDismiss = { selectedEventForTicket = null },
            onConfirmPurchase = { digits ->
                viewModel.buyTicket(event, digits) {
                    selectedEventForTicket = null
                }
            }
        )
    }

    if (showNotifications) {
        NotificationsSheet(
            notifications = state.notifications,
            onDismiss = { showNotifications = false },
            onMarkRead = { id -> viewModel.markNotificationRead(id) }
        )
    }
}
