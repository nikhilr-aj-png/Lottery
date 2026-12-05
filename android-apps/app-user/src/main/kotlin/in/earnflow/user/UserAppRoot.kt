package `in`.earnflow.user

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Login
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.CardGiftcard
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.MonetizationOn
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.WorkspacePremium
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.ui.EarnFlowAdaptiveScaffold
import `in`.earnflow.core.ui.EarnFlowColors
import `in`.earnflow.core.ui.EarnFlowSplashScreen
import `in`.earnflow.core.ui.LocalResponsiveSpec
import `in`.earnflow.core.ui.NavItem
import `in`.earnflow.user.screens.AuthRequiredPromptScreen
import `in`.earnflow.user.screens.LeaderboardScreen
import `in`.earnflow.user.screens.LobbyScreen
import `in`.earnflow.user.screens.MyTicketsScreen
import `in`.earnflow.user.screens.ProfileAndSupportScreen
import `in`.earnflow.user.screens.PromotionScreen
import `in`.earnflow.user.screens.ResultsScreen
import `in`.earnflow.user.screens.RewardsScreen
import `in`.earnflow.user.screens.TransactionHistoryScreen
import `in`.earnflow.user.screens.UsernameSetupDialog
import `in`.earnflow.user.screens.VipMembershipScreen
import `in`.earnflow.user.screens.WalletScreen
import `in`.earnflow.user.screens.WebsiteAuthModal
import `in`.earnflow.user.screens.WebsiteNotificationsModal
import `in`.earnflow.user.screens.WebsiteTicketModal
import java.util.Locale
import kotlinx.coroutines.delay

@Composable
fun UserAppRoot(viewModel: UserViewModel) {
    val state by viewModel.state.collectAsState()
    val snackbarHostState = remember { SnackbarHostState() }
    val spec = LocalResponsiveSpec.current

    var currentRoute by remember { mutableStateOf("lotteries") }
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

    // Exact Sidebar.tsx navSections: Lottery + Account & Hub
    val sidebarNavItems = remember {
        listOf(
            NavItem("lotteries", "Home", Icons.Default.GridView, section = "Lottery"),
            NavItem("tickets", "My Ticket", Icons.Default.ConfirmationNumber, section = "Lottery"),
            NavItem("results", "Results", Icons.Default.EmojiEvents, section = "Lottery"),
            NavItem("leaderboard", "Leaderboard", Icons.Default.WorkspacePremium, section = "Lottery"),
            NavItem("rewards", "Daily Bonus", Icons.Default.CardGiftcard, section = "Account & Hub", tag = "FREE"),
            NavItem("wallet", "USDT Wallet", Icons.Default.AccountBalanceWallet, section = "Account & Hub"),
            NavItem("promotion", "Promotions & Referral", Icons.Default.Share, section = "Account & Hub", tag = "HOT"),
            NavItem("transactions", "Transaction History", Icons.Default.History, section = "Account & Hub")
        )
    }

    // Exact Navbar.tsx lines 552-624: Strictly 4 mobile bottom items (< 768dp): Home, Wallet, Promotion, Profile
    val bottomQuickItems = remember {
        listOf(
            NavItem("lotteries", "Home", Icons.Default.LocalFireDepartment),
            NavItem("wallet", "Wallet", Icons.Default.AccountBalanceWallet),
            NavItem("promotion", "Promotion", Icons.Default.CardGiftcard),
            NavItem("profile", "Profile", Icons.Default.Person)
        )
    }

    val protectedRoutes = remember {
        setOf("tickets", "wallet", "rewards", "promotion", "transactions", "leaderboard", "vip-membership", "profile")
    }

    val unreadCount = state.notifications.count { !it.isRead && !it.isCleared }

    fun navigateTo(route: String) {
        if (route in protectedRoutes && !state.isAuthenticated) {
            showAuthDialog = true
        } else {
            currentRoute = route
        }
    }

    val usernameLabel = state.profile?.username?.let { "@$it" }
        ?: state.profile?.email?.substringBefore('@')
        ?: "Profile"

    EarnFlowAdaptiveScaffold(
        appTitle = "EarnFlow.in",
        appBadge = "4-DIGIT USDT",
        navItems = sidebarNavItems,
        bottomNavItems = bottomQuickItems,
        currentRoute = currentRoute,
        onSelectRoute = ::navigateTo,
        snackbarHostState = snackbarHostState,
        logoPainter = painterResource(id = R.drawable.earnflow_logo),
        brandPrefix = "EarnFlow",
        brandAccent = ".in",
        brandSubtitle = "Online Gaming Platform · USDT",
        isAdminMode = false,
        walletBalanceUsdt = state.wallet.balance,
        onOpenWallet = { navigateTo("wallet") },
        topBarContainerColor = EarnFlowColors.Background,
        topBarActions = {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(if (spec.isUltraCompact) 4.dp else 7.dp),
                modifier = Modifier.padding(end = spec.headerHorizontalPadding)
            ) {
                // Sound FX toggle button matching Navbar.tsx lines 236-258
                Surface(
                    color = EarnFlowColors.SurfaceElevated,
                    shape = RoundedCornerShape(if (spec.isUltraCompact) 8.dp else 11.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.BorderControl),
                    modifier = Modifier
                        .size(if (spec.isUltraCompact) 28.dp else 36.dp)
                        .clip(RoundedCornerShape(if (spec.isUltraCompact) 8.dp else 11.dp))
                        .clickable { viewModel.toggleSound() }
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = if (state.soundEnabled) Icons.AutoMirrored.Filled.VolumeUp else Icons.AutoMirrored.Filled.VolumeOff,
                            contentDescription = "Toggle Sound FX",
                            tint = if (state.soundEnabled) EarnFlowColors.GoldSecondary else EarnFlowColors.TextDim,
                            modifier = Modifier.size(if (spec.isUltraCompact) 14.dp else 17.dp)
                        )
                    }
                }

                if (state.isAuthenticated) {
                    // USDT Balance Pill (Navbar.tsx lines 305-318)
                    Surface(
                        color = EarnFlowColors.SurfaceElevated,
                        shape = RoundedCornerShape(if (spec.isUltraCompact) 8.dp else 11.dp),
                        border = BorderStroke(1.dp, EarnFlowColors.Emerald.copy(alpha = 0.35f)),
                        modifier = Modifier
                            .clip(RoundedCornerShape(if (spec.isUltraCompact) 8.dp else 11.dp))
                            .clickable { navigateTo("wallet") }
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = if (spec.isUltraCompact) 6.dp else 9.dp, vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Icon(
                                Icons.Default.MonetizationOn,
                                contentDescription = null,
                                tint = EarnFlowColors.EmeraldBright,
                                modifier = Modifier.size(if (spec.isUltraCompact) 12.dp else 14.dp)
                            )
                            Text(
                                text = String.format(Locale.US, "%.2f", state.wallet.balance),
                                color = EarnFlowColors.EmeraldBright,
                                fontFamily = FontFamily.Monospace,
                                fontWeight = FontWeight.Bold,
                                fontSize = if (spec.isUltraCompact) 10.sp else 12.sp
                            )
                            Text(
                                text = "USDT",
                                color = EarnFlowColors.EmeraldBright,
                                fontFamily = FontFamily.Monospace,
                                fontWeight = FontWeight.ExtraBold,
                                fontSize = if (spec.isUltraCompact) 8.5.sp else 10.sp
                            )
                        }
                    }

                    // Realtime Notifications Bell (Navbar.tsx lines 322-348)
                    Surface(
                        color = EarnFlowColors.SurfaceElevated,
                        shape = RoundedCornerShape(if (spec.isUltraCompact) 8.dp else 11.dp),
                        border = BorderStroke(1.dp, EarnFlowColors.BorderControl),
                        modifier = Modifier
                            .size(if (spec.isUltraCompact) 28.dp else 36.dp)
                            .clip(RoundedCornerShape(if (spec.isUltraCompact) 8.dp else 11.dp))
                            .clickable { showNotifications = true }
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            BadgedBox(
                                badge = {
                                    if (unreadCount > 0) {
                                        Badge(containerColor = EarnFlowColors.GoldAmber500, contentColor = Color.Black) {
                                            Text("${if (unreadCount > 9) "9+" else unreadCount}", fontSize = 8.sp, fontWeight = FontWeight.Black)
                                        }
                                    }
                                }
                            ) {
                                Icon(
                                    Icons.Default.Notifications,
                                    contentDescription = "Notifications",
                                    tint = EarnFlowColors.TextMuted,
                                    modifier = Modifier.size(if (spec.isUltraCompact) 14.dp else 17.dp)
                                )
                            }
                        }
                    }

                    // Profile Pill: hidden < 640dp (hidden sm:flex in Navbar.tsx line 514)
                    if (spec.showTopProfilePill) {
                        val onProfile = currentRoute == "profile"
                        Surface(
                            color = if (onProfile) EarnFlowColors.GoldSecondary else EarnFlowColors.SurfaceControl,
                            shape = RoundedCornerShape(11.dp),
                            border = BorderStroke(1.dp, if (onProfile) Color(0xFFFFF2A3) else EarnFlowColors.BorderControl),
                            modifier = Modifier
                                .clip(RoundedCornerShape(11.dp))
                                .clickable { navigateTo("profile") }
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 9.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(18.dp)
                                        .clip(CircleShape)
                                        .background(if (onProfile) EarnFlowColors.BaseWell.copy(alpha = 0.2f) else EarnFlowColors.Emerald.copy(alpha = 0.2f)),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Icon(
                                        Icons.Default.Person,
                                        contentDescription = null,
                                        tint = if (onProfile) EarnFlowColors.BaseWell else EarnFlowColors.Emerald,
                                        modifier = Modifier.size(11.dp)
                                    )
                                }
                                Text(
                                    text = usernameLabel,
                                    color = if (onProfile) EarnFlowColors.BaseWell else Color.White,
                                    fontFamily = FontFamily.Monospace,
                                    fontWeight = FontWeight.Bold,
                                    fontSize = 11.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.widthIn(max = 110.dp)
                                )
                                Icon(
                                    Icons.Default.KeyboardArrowDown,
                                    contentDescription = null,
                                    tint = if (onProfile) EarnFlowColors.BaseWell else EarnFlowColors.TextMuted,
                                    modifier = Modifier.size(14.dp)
                                )
                            }
                        }
                    }
                } else {
                    // Login CTA button matching Navbar.tsx lines 535-541
                    Button(
                        onClick = { showAuthDialog = true },
                        shape = RoundedCornerShape(if (spec.isUltraCompact) 8.dp else 11.dp),
                        contentPadding = PaddingValues(
                            horizontal = if (spec.isUltraCompact) 8.dp else 14.dp,
                            vertical = if (spec.isUltraCompact) 4.dp else 7.dp
                        ),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = EarnFlowColors.GoldSecondary,
                            contentColor = EarnFlowColors.BaseWell
                        )
                    ) {
                        Icon(Icons.AutoMirrored.Filled.Login, contentDescription = null, modifier = Modifier.size(if (spec.isUltraCompact) 12.dp else 15.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("Login", fontWeight = FontWeight.ExtraBold, fontSize = if (spec.isUltraCompact) 11.sp else 12.5.sp)
                    }
                }
            }
        }
    ) { padding ->
        when {
            currentRoute == "lotteries" -> LobbyScreen(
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
                onOpenVip = { navigateTo("vip-membership") },
                onViewResults = { currentRoute = "results" },
                onNavigateTab = ::navigateTo
            )
            currentRoute == "results" -> ResultsScreen(state = state, contentPadding = padding)
            !state.isAuthenticated && currentRoute in protectedRoutes -> AuthRequiredPromptScreen(
                title = when (currentRoute) {
                    "tickets" -> "My Lottery Tickets"
                    "wallet" -> "USDT Wallet & 24h Payouts"
                    "rewards" -> "Daily Bonus & Spin Wheel Rewards"
                    "promotion" -> "Promotions & Referral Program"
                    "transactions" -> "Transaction History"
                    "leaderboard" -> "Player Leaderboard"
                    "vip-membership" -> "VIP Membership"
                    else -> "Player Profile & Account Settings"
                },
                contentPadding = padding,
                onLogin = { showAuthDialog = true },
                onHome = { currentRoute = "lotteries" }
            )
            currentRoute == "tickets" -> MyTicketsScreen(
                state = state,
                contentPadding = padding,
                onExplorePools = { currentRoute = "lotteries" }
            )
            currentRoute == "wallet" -> WalletScreen(
                state = state,
                contentPadding = padding,
                onCreateDeposit = { amt -> viewModel.createDeposit(amt) },
                onRequestWithdrawal = { amt, addr -> viewModel.requestWithdrawal(amt, addr) },
                onOpenTransactionHistory = { currentRoute = "transactions" }
            )
            currentRoute == "rewards" -> RewardsScreen(
                state = state,
                contentPadding = padding,
                onClaimDaily = { viewModel.claimDailyBonus() },
                onSpinWheel = { viewModel.spinWheel() }
            )
            currentRoute == "promotion" -> PromotionScreen(state = state, contentPadding = padding)
            currentRoute == "transactions" -> TransactionHistoryScreen(state = state, contentPadding = padding)
            currentRoute == "leaderboard" -> LeaderboardScreen(state = state, contentPadding = padding)
            currentRoute == "vip-membership" -> VipMembershipScreen(
                state = state,
                contentPadding = padding,
                onBuyVip = { planId -> viewModel.buyVip(planId) }
            )
            currentRoute == "profile" -> ProfileAndSupportScreen(
                state = state,
                contentPadding = padding,
                onSaveTrc20 = { addr -> viewModel.saveTrc20(addr) },
                onSaveUsername = { uname -> viewModel.savePermanentUsername(uname) },
                onSubmitSupport = { sub, msg -> viewModel.submitSupport(sub, msg) },
                onOpenVip = { currentRoute = "vip-membership" },
                onSignOut = {
                    viewModel.signOut()
                    currentRoute = "lotteries"
                }
            )
        }
    }

    if (showAuthDialog && !state.isAuthenticated) {
        WebsiteAuthModal(
            state = state,
            onDismiss = {
                viewModel.clearAuthError()
                viewModel.resetUsernameCheck()
                showAuthDialog = false
            },
            onSignIn = { e, p -> viewModel.signIn(e, p) },
            onGoogleSignIn = { viewModel.signInWithGoogle() },
            onUsernameChange = { raw -> viewModel.checkUsernameLive(raw) },
            onRequestSignup = { e, u, p -> viewModel.requestSignup(e, u, p) },
            onVerifySignupOtp = { code -> viewModel.verifySignupOtp(code) },
            onResendOtp = { viewModel.resendSignupOtp() },
            onResetSignup = { viewModel.resetSignupFlow() },
            onRequestRecovery = { e -> viewModel.requestPasswordReset(e) },
            onCompleteRecovery = { code, pwd, confirmPwd ->
                viewModel.completePasswordReset(code, pwd, confirmPwd) {
                    showAuthDialog = false
                }
            },
            onResetRecovery = { viewModel.resetRecoveryFlow() }
        )
    }

    // One-Time Username Setup Dialog after Google OAuth (UsernameSetupModal.tsx)
    if (state.needsUsernameSetup) {
        UsernameSetupDialog(
            suggestedEmailPrefix = state.profile?.email.orEmpty(),
            state = state,
            onUsernameChange = { raw -> viewModel.checkUsernameLive(raw) },
            onConfirmUsername = { uname -> viewModel.savePermanentUsername(uname) }
        )
    }

    selectedEventForTicket?.let { event ->
        WebsiteTicketModal(
            event = event,
            takenNumbers = state.takenTicketsForSelected,
            walletBalance = state.wallet.balance,
            nowMs = state.currentTimeMs,
            isBusy = state.isBusy,
            onDismiss = { selectedEventForTicket = null },
            onConfirmPurchase = { digitsList ->
                viewModel.buyTicketsBatch(event, digitsList) {
                    selectedEventForTicket = null
                }
            }
        )
    }

    if (showNotifications) {
        WebsiteNotificationsModal(
            notifications = state.notifications,
            onDismiss = { showNotifications = false },
            onMarkRead = { id -> viewModel.markNotificationRead(id) },
            onMarkAllRead = { viewModel.markAllNotificationsRead() }
        )
    }
}
