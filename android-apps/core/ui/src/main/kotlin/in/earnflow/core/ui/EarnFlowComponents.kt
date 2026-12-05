package `in`.earnflow.core.ui

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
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
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Logout
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.rememberDrawerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Locale
import kotlinx.coroutines.launch

data class NavItem(
    val route: String,
    val label: String,
    val icon: ImageVector,
    val section: String = "Menu",
    val tag: String? = null,
    val compactCount: Int? = null,
    val badgeTone: String = "amber"
)

@Composable
fun EarnFlowSplashScreen(
    logoPainter: Painter,
    brandPrefix: String = "EarnFlow",
    brandAccent: String = ".in",
    subtitle: String = "OFFICIAL 4-DIGIT USDT LOTTERY",
    isAdminTheme: Boolean = false
) {
    val infiniteTransition = rememberInfiniteTransition(label = "splashPulse")
    val pulseScale by infiniteTransition.animateFloat(
        initialValue = 0.96f,
        targetValue = 1.04f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 1000, easing = FastOutSlowInEasing),
            repeatMode = RepeatMode.Reverse
        ),
        label = "logoScale"
    )

    val bg = if (isAdminTheme) EarnFlowColors.SurfaceDark else EarnFlowColors.Background

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(
                Brush.radialGradient(
                    colors = listOf(
                        EarnFlowColors.HeroGradEnd.copy(alpha = 0.72f),
                        bg
                    )
                )
            ),
        contentAlignment = Alignment.Center
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier.padding(24.dp)
        ) {
            Box(
                modifier = Modifier
                    .scale(pulseScale)
                    .size(104.dp)
                    .clip(RoundedCornerShape(28.dp))
                    .background(EarnFlowColors.SurfaceRecessed)
                    .border(
                        width = 2.dp,
                        brush = Brush.linearGradient(
                            listOf(EarnFlowColors.GoldPrimary, EarnFlowColors.GoldAmberDeep)
                        ),
                        shape = RoundedCornerShape(28.dp)
                    )
                    .padding(6.dp),
                contentAlignment = Alignment.Center
            ) {
                Image(
                    painter = logoPainter,
                    contentDescription = "$brandPrefix$brandAccent Logo",
                    modifier = Modifier
                        .fillMaxSize()
                        .clip(RoundedCornerShape(22.dp)),
                    contentScale = ContentScale.Crop
                )
            }

            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text(
                    text = buildAnnotatedString {
                        withStyle(SpanStyle(color = EarnFlowColors.TextPrimary, fontWeight = FontWeight.Black)) {
                            append(brandPrefix)
                        }
                        withStyle(SpanStyle(color = EarnFlowColors.GoldSecondary, fontWeight = FontWeight.Black)) {
                            append(brandAccent)
                        }
                    },
                    fontSize = 30.sp,
                    letterSpacing = (-0.5).sp
                )
                Spacer(Modifier.height(6.dp))
                StatusPill(
                    text = subtitle,
                    containerColor = EarnFlowColors.GoldSecondary.copy(alpha = 0.14f),
                    contentColor = EarnFlowColors.GoldSecondary
                )
            }

            Spacer(Modifier.height(10.dp))
            CircularProgressIndicator(
                modifier = Modifier.size(28.dp),
                color = EarnFlowColors.GoldSecondary,
                trackColor = EarnFlowColors.BorderSubtle,
                strokeWidth = 2.5.dp
            )
        }
    }
}

@Composable
fun GoogleLogoIcon(modifier: Modifier = Modifier.size(18.dp)) {
    Canvas(modifier = modifier) {
        val w = size.width
        val h = size.height
        val stroke = w * 0.2f
        val pad = stroke / 2f
        val arcSize = Size(w - stroke, h - stroke)
        val topLeft = Offset(pad, pad)

        drawArc(
            color = Color(0xFFEA4335),
            startAngle = -145f,
            sweepAngle = 100f,
            useCenter = false,
            topLeft = topLeft,
            size = arcSize,
            style = Stroke(width = stroke, cap = StrokeCap.Butt)
        )
        drawArc(
            color = Color(0xFFFBBC05),
            startAngle = 140f,
            sweepAngle = 75f,
            useCenter = false,
            topLeft = topLeft,
            size = arcSize,
            style = Stroke(width = stroke, cap = StrokeCap.Butt)
        )
        drawArc(
            color = Color(0xFF34A853),
            startAngle = 45f,
            sweepAngle = 95f,
            useCenter = false,
            topLeft = topLeft,
            size = arcSize,
            style = Stroke(width = stroke, cap = StrokeCap.Butt)
        )
        drawArc(
            color = Color(0xFF4285F4),
            startAngle = -35f,
            sweepAngle = 82f,
            useCenter = false,
            topLeft = topLeft,
            size = arcSize,
            style = Stroke(width = stroke, cap = StrokeCap.Butt)
        )
        val barPath = Path().apply {
            moveTo(w * 0.52f, h * 0.49f)
            lineTo(w * 0.92f, h * 0.49f)
        }
        drawPath(
            path = barPath,
            color = Color(0xFF4285F4),
            style = Stroke(width = stroke * 0.9f, cap = StrokeCap.Butt)
        )
    }
}

@Composable
private fun WebsiteSidebarContent(
    logoPainter: Painter?,
    brandPrefix: String,
    brandAccent: String,
    brandSubtitle: String,
    navItems: List<NavItem>,
    currentRoute: String,
    isAdminMode: Boolean,
    isDesktopSidebar: Boolean,
    isCollapsed: Boolean,
    walletBalanceUsdt: Double?,
    onSelectRoute: (String) -> Unit,
    onOpenWallet: (() -> Unit)? = null,
    onOpenUserSite: (() -> Unit)? = null,
    onSignOut: (() -> Unit)? = null,
    onCloseDrawer: (() -> Unit)? = null
) {
    val grouped = navItems.groupBy { it.section }
    val bgColor = if (isAdminMode) EarnFlowColors.SurfaceAdminSidebar else EarnFlowColors.Background

    Column(
        modifier = Modifier
            .fillMaxHeight()
            .background(bgColor)
            .padding(horizontal = if (isCollapsed) 8.dp else 10.dp, vertical = 12.dp)
    ) {
        if (!isDesktopSidebar) {
            // Mobile / Tablet Drawer Header (Sidebar.tsx & AdminConsole.tsx)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 4.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    if (logoPainter != null) {
                        Box(
                            modifier = Modifier
                                .size(32.dp)
                                .clip(CircleShape)
                                .border(1.5.dp, EarnFlowColors.GoldPrimary.copy(alpha = 0.5f), CircleShape)
                                .background(EarnFlowColors.SurfaceRecessed)
                        ) {
                            Image(
                                painter = logoPainter,
                                contentDescription = brandPrefix,
                                modifier = Modifier.fillMaxSize(),
                                contentScale = ContentScale.Crop
                            )
                        }
                    }
                    Column {
                        Text(
                            text = buildAnnotatedString {
                                withStyle(SpanStyle(color = EarnFlowColors.TextPrimary, fontWeight = FontWeight.ExtraBold)) {
                                    append(brandPrefix)
                                }
                                withStyle(SpanStyle(color = EarnFlowColors.GoldSecondary, fontWeight = FontWeight.ExtraBold)) {
                                    append(brandAccent)
                                }
                            },
                            fontSize = 15.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = brandSubtitle,
                            color = EarnFlowColors.TextMuted,
                            fontSize = 9.5.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
                if (onCloseDrawer != null) {
                    Surface(
                        color = EarnFlowColors.SurfaceCard,
                        shape = RoundedCornerShape(10.dp),
                        border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle),
                        modifier = Modifier
                            .size(32.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .clickable(onClick = onCloseDrawer)
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Icon(Icons.Default.Close, contentDescription = "Close Menu", tint = Color(0xFFFB7185), modifier = Modifier.size(16.dp))
                        }
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
            HorizontalDivider(color = EarnFlowColors.BorderSubtle)
            Spacer(Modifier.height(8.dp))
        } else if (isAdminMode) {
            // Admin Desktop Sidebar Header ("Admin Modules [11]")
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 6.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = if (isCollapsed) Arrangement.Center else Arrangement.SpaceBetween
            ) {
                if (!isCollapsed) {
                    Text(
                        text = "ADMIN MODULES",
                        color = EarnFlowColors.TextDim,
                        fontSize = 10.sp,
                        fontFamily = FontFamily.Monospace,
                        fontWeight = FontWeight.Bold
                    )
                }
                StatusPill(
                    text = "${navItems.size}",
                    containerColor = EarnFlowColors.GoldAmber500.copy(alpha = 0.12f),
                    contentColor = EarnFlowColors.GoldSecondary
                )
            }
            HorizontalDivider(color = EarnFlowColors.BorderSubtle)
            Spacer(Modifier.height(8.dp))
        }

        // Scrollable Nav Items
        Column(
            modifier = Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            grouped.forEach { (sectionName, items) ->
                if (!isAdminMode) {
                    if (!isCollapsed) {
                        Text(
                            text = sectionName.uppercase(Locale.US),
                            color = EarnFlowColors.TextMuted,
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 0.8.sp,
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp)
                        )
                    } else {
                        HorizontalDivider(
                            color = EarnFlowColors.BorderSubtle,
                            modifier = Modifier.padding(vertical = 8.dp, horizontal = 8.dp)
                        )
                    }
                }

                items.forEach { item ->
                    val selected = currentRoute == item.route

                    // Matches Sidebar.tsx line 181 & AdminConsole.tsx line 923
                    val rowModifier = when {
                        selected && !isAdminMode && !isDesktopSidebar -> Modifier.background(
                            EarnFlowColors.PurpleDrawerActive,
                            RoundedCornerShape(10.dp)
                        )
                        selected && !isAdminMode && isDesktopSidebar -> Modifier.background(
                            EarnFlowColors.GoldAmber500,
                            RoundedCornerShape(12.dp)
                        )
                        selected && isAdminMode -> Modifier.background(
                            Brush.horizontalGradient(
                                listOf(Color(0xFFFBBF24), EarnFlowColors.GoldAmber500)
                            ),
                            RoundedCornerShape(12.dp)
                        )
                        else -> Modifier
                    }

                    val activeContentColor = when {
                        selected && !isAdminMode && !isDesktopSidebar -> Color.White
                        selected -> Color.Black
                        else -> EarnFlowColors.TextMuted
                    }
                    val iconTint = when {
                        selected -> activeContentColor
                        isAdminMode -> EarnFlowColors.TextMuted
                        else -> EarnFlowColors.GoldSecondary
                    }

                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 2.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .then(rowModifier)
                            .clickable { onSelectRoute(item.route) }
                            .padding(
                                horizontal = if (isCollapsed) 0.dp else 10.dp,
                                vertical = if (isCollapsed) 11.dp else 10.dp
                            ),
                        contentAlignment = if (isCollapsed) Alignment.Center else Alignment.CenterStart
                    ) {
                        if (isCollapsed) {
                            Box(contentAlignment = Alignment.Center) {
                                Icon(
                                    imageVector = item.icon,
                                    contentDescription = item.label,
                                    tint = iconTint,
                                    modifier = Modifier.size(19.dp)
                                )
                                if (item.compactCount != null && item.compactCount > 0) {
                                    Box(
                                        modifier = Modifier
                                            .align(Alignment.TopEnd)
                                            .size(14.dp)
                                            .clip(CircleShape)
                                            .background(EarnFlowColors.GoldSecondary),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Text(
                                            text = "${item.compactCount}",
                                            color = Color.Black,
                                            fontSize = 8.sp,
                                            fontWeight = FontWeight.Black,
                                            fontFamily = FontFamily.Monospace
                                        )
                                    }
                                }
                            }
                        } else {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Icon(
                                    imageVector = item.icon,
                                    contentDescription = item.label,
                                    tint = iconTint,
                                    modifier = Modifier.size(17.dp)
                                )
                                Text(
                                    text = item.label,
                                    color = activeContentColor,
                                    fontWeight = if (selected) FontWeight.ExtraBold else FontWeight.SemiBold,
                                    fontSize = 12.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                                if (!item.tag.isNullOrBlank()) {
                                    val pillBg = when {
                                        selected && !isDesktopSidebar && !isAdminMode -> Color.Black.copy(alpha = 0.3f)
                                        selected -> Color.Black.copy(alpha = 0.25f)
                                        item.badgeTone == "red-solid" -> EarnFlowColors.Danger
                                        item.badgeTone == "amber-solid" -> EarnFlowColors.GoldAmber500
                                        else -> EarnFlowColors.GoldAmber500.copy(alpha = 0.16f)
                                    }
                                    val pillFg = when {
                                        selected -> if (isAdminMode || isDesktopSidebar) EarnFlowColors.GoldPrimary else Color.White
                                        item.badgeTone == "red-solid" -> Color.White
                                        item.badgeTone == "amber-solid" -> Color.Black
                                        else -> EarnFlowColors.GoldSecondary
                                    }
                                    Surface(
                                        color = pillBg,
                                        shape = RoundedCornerShape(6.dp)
                                    ) {
                                        Text(
                                            text = item.tag,
                                            color = pillFg,
                                            fontSize = 8.5.sp,
                                            fontWeight = FontWeight.Black,
                                            fontFamily = FontFamily.Monospace,
                                            modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp),
                                            maxLines = 1
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
                Spacer(Modifier.height(6.dp))
            }
        }

        // Bottom Sidebar Footer Widget (User: USDT Wallet Balance Card | Admin: User Site + Lock & Sign Out)
        HorizontalDivider(color = EarnFlowColors.BorderSubtle)
        Spacer(Modifier.height(8.dp))
        if (!isAdminMode) {
            val bal = walletBalanceUsdt ?: 0.0
            if (!isCollapsed) {
                Surface(
                    color = EarnFlowColors.SurfaceCard,
                    shape = RoundedCornerShape(14.dp),
                    border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle),
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .clickable { onOpenWallet?.invoke() }
                ) {
                    Column(modifier = Modifier.padding(10.dp)) {
                        Text(
                            text = "USDT WALLET BALANCE",
                            color = EarnFlowColors.TextMuted,
                            fontSize = 8.5.sp,
                            fontWeight = FontWeight.Bold
                        )
                        Spacer(Modifier.height(3.dp))
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = String.format(Locale.US, "%.2f USDT", bal),
                                color = EarnFlowColors.EmeraldBright,
                                fontFamily = FontFamily.Monospace,
                                fontWeight = FontWeight.Black,
                                fontSize = 13.sp
                            )
                            Text(
                                text = "TRC-20",
                                color = EarnFlowColors.EmeraldBright,
                                fontFamily = FontFamily.Monospace,
                                fontWeight = FontWeight.Bold,
                                fontSize = 9.5.sp
                            )
                        }
                    }
                }
            } else {
                Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                    Surface(
                        color = EarnFlowColors.SurfaceCard,
                        shape = RoundedCornerShape(10.dp),
                        border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle),
                        modifier = Modifier
                            .size(38.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .clickable { onOpenWallet?.invoke() }
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Icon(
                                Icons.Default.AccountBalanceWallet,
                                contentDescription = "Open Wallet",
                                tint = EarnFlowColors.EmeraldBright,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                }
            }
        } else if (!isDesktopSidebar) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (onOpenUserSite != null) {
                    OutlinedButton(
                        onClick = onOpenUserSite,
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(12.dp),
                        border = BorderStroke(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.35f)),
                        colors = ButtonDefaults.outlinedButtonColors(
                            containerColor = EarnFlowColors.GoldAmber500.copy(alpha = 0.14f),
                            contentColor = EarnFlowColors.GoldSecondary
                        )
                    ) {
                        Icon(Icons.AutoMirrored.Filled.OpenInNew, contentDescription = null, modifier = Modifier.size(14.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("Open User Site", fontSize = 11.sp, fontWeight = FontWeight.Bold)
                    }
                }
                if (onSignOut != null) {
                    OutlinedButton(
                        onClick = onSignOut,
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(12.dp),
                        border = BorderStroke(1.dp, EarnFlowColors.Danger.copy(alpha = 0.35f)),
                        colors = ButtonDefaults.outlinedButtonColors(
                            containerColor = EarnFlowColors.DangerContainer,
                            contentColor = EarnFlowColors.Danger
                        )
                    ) {
                        Icon(Icons.AutoMirrored.Filled.Logout, contentDescription = null, modifier = Modifier.size(14.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("Lock & Sign Out", fontSize = 11.sp, fontWeight = FontWeight.Bold)
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EarnFlowAdaptiveScaffold(
    appTitle: String,
    appBadge: String,
    navItems: List<NavItem>,
    currentRoute: String,
    onSelectRoute: (String) -> Unit,
    snackbarHostState: SnackbarHostState,
    logoPainter: Painter? = null,
    brandPrefix: String = "EarnFlow",
    brandAccent: String = ".in",
    brandSubtitle: String = "Online Gaming Platform · USDT",
    bottomNavItems: List<NavItem> = navItems.take(4),
    isAdminMode: Boolean = false,
    walletBalanceUsdt: Double? = null,
    onOpenWallet: (() -> Unit)? = null,
    onOpenUserSite: (() -> Unit)? = null,
    onSignOut: (() -> Unit)? = null,
    topBarContainerColor: Color = EarnFlowColors.Background,
    topBarActions: @Composable () -> Unit = {},
    content: @Composable (PaddingValues) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    val mode = if (isAdminMode) spec.adminNavigationMode else spec.navigationMode
    val hasDesktopSidebar = mode == NavigationMode.COLLAPSED_SIDEBAR || mode == NavigationMode.PERMANENT_DRAWER
    val defaultCollapsed = mode == NavigationMode.COLLAPSED_SIDEBAR

    var isSidebarCollapsed by remember(spec.viewport, isAdminMode) {
        mutableStateOf(defaultCollapsed)
    }
    LaunchedEffect(spec.viewport, isAdminMode) {
        isSidebarCollapsed = defaultCollapsed
    }

    val drawerState = rememberDrawerState(DrawerValue.Closed)
    val scope = rememberCoroutineScope()

    val scaffoldBody: @Composable () -> Unit = {
        Scaffold(
            containerColor = if (isAdminMode) EarnFlowColors.SurfaceDark else EarnFlowColors.Background,
            snackbarHost = { SnackbarHost(hostState = snackbarHostState) },
            topBar = {
                Column {
                    TopAppBar(
                        colors = TopAppBarDefaults.topAppBarColors(
                            containerColor = topBarContainerColor,
                            titleContentColor = EarnFlowColors.TextPrimary
                        ),
                        navigationIcon = {
                            Surface(
                                color = if (isAdminMode) EarnFlowColors.SurfaceElevated else EarnFlowColors.SurfaceCard,
                                shape = RoundedCornerShape(if (spec.isUltraCompact) 8.dp else 11.dp),
                                border = BorderStroke(1.dp, EarnFlowColors.BorderSubtle),
                                modifier = Modifier
                                    .padding(start = spec.headerHorizontalPadding, end = 6.dp)
                                    .size(if (spec.isUltraCompact) 28.dp else 36.dp)
                                    .clip(RoundedCornerShape(if (spec.isUltraCompact) 8.dp else 11.dp))
                                    .clickable {
                                        if (hasDesktopSidebar) {
                                            isSidebarCollapsed = !isSidebarCollapsed
                                        } else {
                                            scope.launch {
                                                if (drawerState.isOpen) drawerState.close() else drawerState.open()
                                            }
                                        }
                                    }
                            ) {
                                Box(contentAlignment = Alignment.Center) {
                                    Icon(
                                        imageVector = Icons.Default.Menu,
                                        contentDescription = "Toggle Navigation",
                                        tint = EarnFlowColors.GoldSecondary,
                                        modifier = Modifier.size(if (spec.isUltraCompact) 15.dp else 18.dp)
                                    )
                                }
                            }
                        },
                        title = {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(if (spec.isUltraCompact) 6.dp else 8.dp)
                            ) {
                                if (logoPainter != null) {
                                    Box(
                                        modifier = Modifier
                                            .size(if (spec.isUltraCompact) 26.dp else 34.dp)
                                            .clip(CircleShape)
                                            .border(1.5.dp, EarnFlowColors.GoldPrimary.copy(alpha = 0.5f), CircleShape)
                                            .background(EarnFlowColors.SurfaceRecessed)
                                    ) {
                                        Image(
                                            painter = logoPainter,
                                            contentDescription = appTitle,
                                            modifier = Modifier.fillMaxSize(),
                                            contentScale = ContentScale.Crop
                                        )
                                    }
                                }
                                Column {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                                    ) {
                                        Text(
                                            text = buildAnnotatedString {
                                                withStyle(
                                                    SpanStyle(
                                                        color = EarnFlowColors.TextPrimary,
                                                        fontWeight = FontWeight.ExtraBold
                                                    )
                                                ) {
                                                    append(brandPrefix)
                                                }
                                                if (brandAccent.isNotBlank()) {
                                                    withStyle(
                                                        SpanStyle(
                                                            color = EarnFlowColors.GoldSecondary,
                                                            fontWeight = FontWeight.ExtraBold
                                                        )
                                                    ) {
                                                        append(brandAccent)
                                                    }
                                                }
                                            },
                                            fontSize = when {
                                                spec.isUltraCompact -> 12.sp
                                                spec.widthDp >= 1024 -> 18.sp
                                                spec.widthDp >= 640 -> 17.sp
                                                else -> 15.sp
                                            },
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                        if (isAdminMode && spec.showAdminBadgeInTopBar) {
                                            StatusPill(
                                                text = appBadge,
                                                containerColor = EarnFlowColors.GoldAmber500.copy(alpha = 0.15f),
                                                contentColor = EarnFlowColors.GoldSecondary
                                            )
                                        }
                                    }
                                    if (spec.showTopSubtitle || (isAdminMode && spec.widthDp >= 1024)) {
                                        Text(
                                            text = brandSubtitle,
                                            color = if (isAdminMode) EarnFlowColors.TextWarmMuted else EarnFlowColors.TextMuted,
                                            fontSize = 10.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                }
                            }
                        },
                        actions = { topBarActions() }
                    )
                    HorizontalDivider(color = EarnFlowColors.GoldSecondary.copy(alpha = 0.18f))
                }
            },
            bottomBar = {
                if (mode == NavigationMode.BOTTOM_BAR && !isAdminMode) {
                    Column {
                        HorizontalDivider(color = EarnFlowColors.GoldSecondary.copy(alpha = 0.18f))
                        NavigationBar(
                            containerColor = EarnFlowColors.Background,
                            tonalElevation = 0.dp
                        ) {
                            bottomNavItems.take(4).forEach { item ->
                                val selected = currentRoute == item.route
                                NavigationBarItem(
                                    selected = selected,
                                    onClick = { onSelectRoute(item.route) },
                                    icon = {
                                        Box(
                                            modifier = Modifier
                                                .clip(RoundedCornerShape(10.dp))
                                                .background(
                                                    if (selected) EarnFlowColors.GoldAmber500.copy(alpha = 0.15f)
                                                    else Color.Transparent
                                                )
                                                .padding(horizontal = 8.dp, vertical = 4.dp)
                                        ) {
                                            Icon(
                                                imageVector = item.icon,
                                                contentDescription = item.label,
                                                modifier = Modifier.size(if (spec.isUltraCompact) 18.dp else 20.dp)
                                            )
                                        }
                                    },
                                    label = {
                                        Text(
                                            text = item.label,
                                            fontSize = if (spec.isUltraCompact) 9.5.sp else 10.5.sp,
                                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    },
                                    alwaysShowLabel = true,
                                    colors = NavigationBarItemDefaults.colors(
                                        selectedIconColor = EarnFlowColors.GoldPrimary,
                                        selectedTextColor = EarnFlowColors.GoldPrimary,
                                        indicatorColor = Color.Transparent,
                                        unselectedIconColor = EarnFlowColors.TextMuted,
                                        unselectedTextColor = EarnFlowColors.TextMuted
                                    )
                                )
                            }
                        }
                    }
                }
            }
        ) { innerPadding ->
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(innerPadding),
                contentAlignment = Alignment.TopCenter
            ) {
                Row(
                    modifier = Modifier
                        .let { base ->
                            if (spec.maxContentWidth != Dp.Unspecified) {
                                base.widthIn(max = spec.maxContentWidth).fillMaxWidth().fillMaxHeight()
                            } else {
                                base.fillMaxSize()
                            }
                        }
                ) {
                    if (hasDesktopSidebar) {
                        val sidebarWidth = when {
                            isSidebarCollapsed && isAdminMode -> 72.dp
                            isSidebarCollapsed -> 68.dp
                            else -> 252.dp
                        }
                        Box(
                            modifier = Modifier
                                .fillMaxHeight()
                                .width(sidebarWidth)
                                .animateContentSize()
                        ) {
                            WebsiteSidebarContent(
                                logoPainter = logoPainter,
                                brandPrefix = brandPrefix,
                                brandAccent = brandAccent,
                                brandSubtitle = brandSubtitle,
                                navItems = navItems,
                                currentRoute = currentRoute,
                                isAdminMode = isAdminMode,
                                isDesktopSidebar = true,
                                isCollapsed = isSidebarCollapsed,
                                walletBalanceUsdt = walletBalanceUsdt,
                                onSelectRoute = onSelectRoute,
                                onOpenWallet = onOpenWallet
                            )
                        }
                        Box(
                            modifier = Modifier
                                .fillMaxHeight()
                                .width(1.dp)
                                .background(EarnFlowColors.BorderSubtle)
                        )
                    }

                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                    ) {
                        content(PaddingValues(horizontal = spec.horizontalPadding, vertical = 14.dp))
                    }
                }
            }
        }
    }

    if (!hasDesktopSidebar) {
        ModalNavigationDrawer(
            drawerState = drawerState,
            drawerContent = {
                ModalDrawerSheet(
                    drawerContainerColor = if (isAdminMode) EarnFlowColors.BaseWell else EarnFlowColors.Background,
                    modifier = Modifier.width(if (spec.isUltraCompact) 260.dp else 276.dp)
                ) {
                    WebsiteSidebarContent(
                        logoPainter = logoPainter,
                        brandPrefix = brandPrefix,
                        brandAccent = brandAccent,
                        brandSubtitle = brandSubtitle,
                        navItems = navItems,
                        currentRoute = currentRoute,
                        isAdminMode = isAdminMode,
                        isDesktopSidebar = false,
                        isCollapsed = false,
                        walletBalanceUsdt = walletBalanceUsdt,
                        onSelectRoute = { route ->
                            scope.launch { drawerState.close() }
                            onSelectRoute(route)
                        },
                        onOpenWallet = {
                            scope.launch { drawerState.close() }
                            onOpenWallet?.invoke()
                        },
                        onOpenUserSite = {
                            scope.launch { drawerState.close() }
                            onOpenUserSite?.invoke()
                        },
                        onSignOut = {
                            scope.launch { drawerState.close() }
                            onSignOut?.invoke()
                        },
                        onCloseDrawer = { scope.launch { drawerState.close() } }
                    )
                }
            },
            content = scaffoldBody
        )
    } else {
        scaffoldBody()
    }
}

@Composable
fun EarnFlowInputField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    placeholder: String = "",
    leadingIcon: ImageVector? = null,
    trailingContent: (@Composable () -> Unit)? = null,
    isPassword: Boolean = false,
    passwordVisible: Boolean = false,
    onTogglePassword: (() -> Unit)? = null,
    keyboardType: KeyboardType = KeyboardType.Text,
    singleLine: Boolean = true,
    minLines: Int = 1,
    borderColor: Color = EarnFlowColors.BorderControl,
    modifier: Modifier = Modifier.fillMaxWidth()
) {
    Column(modifier = modifier, verticalArrangement = Arrangement.spacedBy(5.dp)) {
        if (label.isNotBlank()) {
            Text(
                text = label,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                color = EarnFlowColors.TextMuted
            )
        }
        OutlinedTextField(
            value = value,
            onValueChange = onValueChange,
            placeholder = if (placeholder.isNotBlank()) {
                { Text(placeholder, color = EarnFlowColors.TextDim, fontSize = 12.sp) }
            } else null,
            leadingIcon = leadingIcon?.let { icon ->
                { Icon(icon, contentDescription = null, tint = EarnFlowColors.TextDim, modifier = Modifier.size(17.dp)) }
            },
            trailingIcon = {
                when {
                    isPassword && onTogglePassword != null -> {
                        IconButton(onClick = onTogglePassword) {
                            Icon(
                                imageVector = if (passwordVisible) Icons.Default.VisibilityOff else Icons.Default.Visibility,
                                contentDescription = if (passwordVisible) "Hide password" else "Show password",
                                tint = EarnFlowColors.TextDim,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                    trailingContent != null -> trailingContent()
                }
            },
            visualTransformation = if (isPassword && !passwordVisible) PasswordVisualTransformation() else VisualTransformation.None,
            keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
            singleLine = singleLine,
            minLines = minLines,
            shape = RoundedCornerShape(12.dp),
            colors = OutlinedTextFieldDefaults.colors(
                focusedContainerColor = EarnFlowColors.BaseWell,
                unfocusedContainerColor = EarnFlowColors.BaseWell,
                focusedBorderColor = EarnFlowColors.GoldPrimary,
                unfocusedBorderColor = borderColor,
                focusedTextColor = Color.White,
                unfocusedTextColor = Color.White,
                cursorColor = EarnFlowColors.GoldPrimary
            ),
            modifier = Modifier.fillMaxWidth()
        )
    }
}

@Composable
fun FourDigitDialBox(
    label: String,
    digit: String,
    isActive: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    Surface(
        modifier = modifier
            .height(78.dp)
            .clip(RoundedCornerShape(14.dp))
            .clickable(onClick = onClick),
        shape = RoundedCornerShape(14.dp),
        color = EarnFlowColors.BaseWell,
        border = BorderStroke(
            width = if (isActive) 2.dp else 1.5.dp,
            color = if (isActive) EarnFlowColors.GoldPrimary else EarnFlowColors.GoldSecondary.copy(alpha = 0.32f)
        )
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        listOf(Color(0xFF191F2D), Color(0xFF0D1017))
                    )
                ),
            contentAlignment = Alignment.Center
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center
            ) {
                Text(
                    text = label.uppercase(Locale.US),
                    fontSize = 8.5.sp,
                    fontFamily = FontFamily.Monospace,
                    fontWeight = FontWeight.SemiBold,
                    color = EarnFlowColors.TextWarmMuted
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    text = digit,
                    fontSize = 26.sp,
                    fontWeight = FontWeight.Black,
                    color = EarnFlowColors.GoldPrimary
                )
                if (isActive) {
                    Spacer(Modifier.height(2.dp))
                    Box(
                        modifier = Modifier
                            .width(22.dp)
                            .height(2.5.dp)
                            .clip(RoundedCornerShape(999.dp))
                            .background(EarnFlowColors.Emerald)
                    )
                }
            }
        }
    }
}

@Composable
fun <T> ResponsiveGrid(
    items: List<T>,
    modifier: Modifier = Modifier,
    minColumns: Int = 1,
    overrideColumns: Int? = null,
    itemContent: @Composable (T) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    val columns = (overrideColumns ?: spec.gridColumns).coerceAtLeast(minColumns)
    val spacing = spec.sectionSpacing

    if (columns <= 1) {
        Column(
            modifier = modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(spacing)
        ) {
            items.forEach { item ->
                itemContent(item)
            }
        }
    } else {
        val rows = items.chunked(columns)
        Column(
            modifier = modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(spacing)
        ) {
            rows.forEach { rowItems ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(spacing)
                ) {
                    rowItems.forEach { item ->
                        Box(modifier = Modifier.weight(1f)) {
                            itemContent(item)
                        }
                    }
                    repeat(columns - rowItems.size) {
                        Spacer(modifier = Modifier.weight(1f))
                    }
                }
            }
        }
    }
}

@Composable
fun EarnFlowCard(
    modifier: Modifier = Modifier,
    containerColor: Color = EarnFlowColors.SurfaceCard,
    borderColor: Color = EarnFlowColors.BorderSubtle,
    content: @Composable ColumnScope.() -> Unit
) {
    val spec = LocalResponsiveSpec.current
    Card(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = containerColor),
        border = BorderStroke(1.dp, borderColor)
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(spec.cardPadding),
            content = content
        )
    }
}

@Composable
fun StatusPill(
    text: String,
    containerColor: Color,
    contentColor: Color
) {
    Surface(
        color = containerColor,
        shape = RoundedCornerShape(999.dp),
        border = BorderStroke(1.dp, contentColor.copy(alpha = 0.35f))
    ) {
        Text(
            text = text,
            color = contentColor,
            fontSize = 9.5.sp,
            fontWeight = FontWeight.Bold,
            fontFamily = FontFamily.Monospace,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
fun GoldActionButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true
) {
    val spec = LocalResponsiveSpec.current
    Button(
        onClick = onClick,
        enabled = enabled,
        modifier = modifier.height(if (spec.isUltraCompact) 42.dp else 46.dp),
        shape = RoundedCornerShape(12.dp),
        colors = ButtonDefaults.buttonColors(
            containerColor = EarnFlowColors.GoldSecondary,
            contentColor = Color(0xFF0B0E14),
            disabledContainerColor = EarnFlowColors.SurfaceElevated,
            disabledContentColor = EarnFlowColors.TextMuted
        )
    ) {
        Text(
            text = text,
            fontWeight = FontWeight.ExtraBold,
            fontSize = if (spec.isUltraCompact) 12.sp else 13.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
fun StatMetricCard(
    label: String,
    value: String,
    subtext: String? = null,
    accentColor: Color = EarnFlowColors.GoldPrimary
) {
    val spec = LocalResponsiveSpec.current
    EarnFlowCard(
        containerColor = EarnFlowColors.SurfaceRecessed,
        borderColor = accentColor.copy(alpha = 0.3f)
    ) {
        Text(
            text = label.uppercase(Locale.US),
            color = EarnFlowColors.TextMuted,
            fontSize = 10.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        Spacer(Modifier.height(6.dp))
        Text(
            text = value,
            color = accentColor,
            fontSize = if (spec.isUltraCompact) 18.sp else 22.sp,
            fontWeight = FontWeight.Black,
            fontFamily = FontFamily.Monospace,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        if (!subtext.isNullOrBlank()) {
            Spacer(Modifier.height(4.dp))
            Text(
                text = subtext,
                color = EarnFlowColors.TextMuted,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

object EarnFlowFormatters {
    fun usdt(amount: Double): String = String.format(Locale.US, "%.2f USDT", amount)

    fun countdown(drawTimeMs: Long?, nowMs: Long): String {
        if (drawTimeMs == null || drawTimeMs <= 0L) return "LIVE"
        val remainingSec = ((drawTimeMs - nowMs) / 1000L).coerceAtLeast(0L)
        if (remainingSec == 0L) return "DRAW READY"
        val hours = remainingSec / 3600L
        val minutes = (remainingSec % 3600L) / 60L
        val seconds = remainingSec % 60L
        return String.format(Locale.US, "%02d:%02d:%02d", hours, minutes, seconds)
    }
}
