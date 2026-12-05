package `in`.earnflow.core.ui

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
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
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Menu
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
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.NavigationRailItemDefaults
import androidx.compose.material3.PermanentDrawerSheet
import androidx.compose.material3.PermanentNavigationDrawer
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.rememberDrawerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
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
    val tag: String? = null
)

/**
 * Branded Splash Screen displayed at app launch with each app's dedicated emblem.
 */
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
                        EarnFlowColors.HeroGradEnd.copy(alpha = 0.7f),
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
private fun SidebarDrawerContent(
    logoPainter: Painter?,
    brandPrefix: String,
    brandAccent: String,
    brandSubtitle: String,
    navItems: List<NavItem>,
    currentRoute: String,
    onSelectRoute: (String) -> Unit,
    onCloseDrawer: (() -> Unit)? = null
) {
    val grouped = navItems.groupBy { it.section }

    Column(
        modifier = Modifier
            .fillMaxHeight()
            .background(EarnFlowColors.SurfaceDark)
            .verticalScroll(rememberScrollState())
            .padding(14.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                if (logoPainter != null) {
                    Box(
                        modifier = Modifier
                            .size(38.dp)
                            .clip(CircleShape)
                            .border(1.5.dp, EarnFlowColors.GoldSecondary, CircleShape)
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
                        fontSize = 16.sp
                    )
                    Text(
                        text = brandSubtitle,
                        color = EarnFlowColors.TextMuted,
                        fontSize = 10.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
            if (onCloseDrawer != null) {
                IconButton(onClick = onCloseDrawer, modifier = Modifier.size(32.dp)) {
                    Icon(Icons.Default.Close, contentDescription = "Close Menu", tint = EarnFlowColors.TextMuted)
                }
            }
        }

        Spacer(Modifier.height(14.dp))
        HorizontalDivider(color = EarnFlowColors.BorderSubtle)
        Spacer(Modifier.height(12.dp))

        grouped.forEach { (sectionName, items) ->
            Text(
                text = sectionName.uppercase(Locale.US),
                color = EarnFlowColors.TextMuted,
                fontSize = 10.sp,
                fontWeight = FontWeight.Bold,
                letterSpacing = 1.sp,
                modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp)
            )
            items.forEach { item ->
                val selected = currentRoute == item.route
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 2.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(
                            if (selected) {
                                Brush.horizontalGradient(
                                    listOf(
                                        EarnFlowColors.GoldSecondary.copy(alpha = 0.16f),
                                        EarnFlowColors.GoldAmberDeep.copy(alpha = 0.06f)
                                    )
                                )
                            } else {
                                Brush.horizontalGradient(listOf(Color.Transparent, Color.Transparent))
                            }
                        )
                        .then(
                            if (selected) {
                                Modifier.border(
                                    1.dp,
                                    EarnFlowColors.GoldSecondary.copy(alpha = 0.35f),
                                    RoundedCornerShape(12.dp)
                                )
                            } else {
                                Modifier
                            }
                        )
                        .clickable { onSelectRoute(item.route) }
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Icon(
                        imageVector = item.icon,
                        contentDescription = item.label,
                        tint = if (selected) EarnFlowColors.GoldSecondary else EarnFlowColors.TextMuted,
                        modifier = Modifier.size(18.dp)
                    )
                    Text(
                        text = item.label,
                        color = if (selected) EarnFlowColors.GoldSecondary else EarnFlowColors.TextSoft,
                        fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                        fontSize = 13.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    if (!item.tag.isNullOrBlank()) {
                        val isFree = item.tag.equals("FREE", ignoreCase = true)
                        StatusPill(
                            text = item.tag,
                            containerColor = if (isFree) {
                                EarnFlowColors.Emerald.copy(alpha = 0.16f)
                            } else {
                                EarnFlowColors.GoldSecondary.copy(alpha = 0.18f)
                            },
                            contentColor = if (isFree) EarnFlowColors.EmeraldBright else EarnFlowColors.GoldSecondary
                        )
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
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
    brandPrefix: String = appTitle,
    brandAccent: String = "",
    brandSubtitle: String = appBadge,
    bottomNavItems: List<NavItem> = navItems.take(5),
    topBarContainerColor: Color = EarnFlowColors.Background,
    topBarActions: @Composable () -> Unit = {},
    content: @Composable (PaddingValues) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    val drawerState = rememberDrawerState(DrawerValue.Closed)
    val scope = rememberCoroutineScope()

    val scaffoldBody: @Composable () -> Unit = {
        Scaffold(
            containerColor = EarnFlowColors.Background,
            snackbarHost = { SnackbarHost(hostState = snackbarHostState) },
            topBar = {
                Column {
                    TopAppBar(
                        colors = TopAppBarDefaults.topAppBarColors(
                            containerColor = topBarContainerColor,
                            titleContentColor = EarnFlowColors.TextPrimary
                        ),
                        navigationIcon = {
                            if (spec.navigationMode != NavigationMode.PERMANENT_DRAWER) {
                                IconButton(
                                    onClick = {
                                        scope.launch {
                                            if (drawerState.isOpen) drawerState.close() else drawerState.open()
                                        }
                                    }
                                ) {
                                    Icon(
                                        imageVector = Icons.Default.Menu,
                                        contentDescription = "Open Menu",
                                        tint = EarnFlowColors.TextPrimary
                                    )
                                }
                            }
                        },
                        title = {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                if (logoPainter != null) {
                                    Box(
                                        modifier = Modifier
                                            .size(if (spec.isUltraCompact) 30.dp else 36.dp)
                                            .clip(CircleShape)
                                            .border(1.5.dp, EarnFlowColors.GoldSecondary, CircleShape)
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
                                            fontSize = if (spec.isUltraCompact) 14.sp else 17.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                        if (!spec.isUltraCompact && brandAccent == " Admin") {
                                            StatusPill(
                                                text = appBadge,
                                                containerColor = EarnFlowColors.GoldSecondary.copy(alpha = 0.14f),
                                                contentColor = EarnFlowColors.GoldSecondary
                                            )
                                        }
                                    }
                                    if (!spec.isUltraCompact) {
                                        Text(
                                            text = brandSubtitle,
                                            color = EarnFlowColors.TextMuted,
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
                    HorizontalDivider(color = EarnFlowColors.BorderSubtle)
                }
            },
            bottomBar = {
                if (spec.navigationMode == NavigationMode.BOTTOM_BAR) {
                    Column {
                        HorizontalDivider(color = EarnFlowColors.BorderSubtle)
                        NavigationBar(
                            containerColor = EarnFlowColors.SurfaceDark,
                            tonalElevation = 0.dp
                        ) {
                            bottomNavItems.forEach { item ->
                                val selected = currentRoute == item.route
                                NavigationBarItem(
                                    selected = selected,
                                    onClick = { onSelectRoute(item.route) },
                                    icon = {
                                        Icon(
                                            imageVector = item.icon,
                                            contentDescription = item.label,
                                            modifier = Modifier.size(if (spec.isUltraCompact) 18.dp else 21.dp)
                                        )
                                    },
                                    label = {
                                        Text(
                                            text = item.label,
                                            fontSize = if (spec.isUltraCompact) 9.sp else 11.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    },
                                    alwaysShowLabel = !spec.isUltraCompact || selected,
                                    colors = NavigationBarItemDefaults.colors(
                                        selectedIconColor = EarnFlowColors.GoldSecondary,
                                        selectedTextColor = EarnFlowColors.GoldSecondary,
                                        indicatorColor = EarnFlowColors.GoldSecondary.copy(alpha = 0.14f),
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
            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(innerPadding)
            ) {
                if (spec.navigationMode == NavigationMode.NAV_RAIL) {
                    NavigationRail(
                        containerColor = EarnFlowColors.SurfaceDark,
                        modifier = Modifier.fillMaxHeight()
                    ) {
                        Spacer(Modifier.height(10.dp))
                        bottomNavItems.forEach { item ->
                            val selected = currentRoute == item.route
                            NavigationRailItem(
                                selected = selected,
                                onClick = { onSelectRoute(item.route) },
                                icon = { Icon(item.icon, contentDescription = item.label) },
                                label = {
                                    Text(
                                        text = item.label,
                                        fontSize = 10.sp,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                },
                                colors = NavigationRailItemDefaults.colors(
                                    selectedIconColor = EarnFlowColors.GoldSecondary,
                                    selectedTextColor = EarnFlowColors.GoldSecondary,
                                    indicatorColor = EarnFlowColors.GoldSecondary.copy(alpha = 0.14f),
                                    unselectedIconColor = EarnFlowColors.TextMuted,
                                    unselectedTextColor = EarnFlowColors.TextMuted
                                )
                            )
                        }
                    }
                }

                Box(
                    modifier = Modifier.fillMaxSize(),
                    contentAlignment = Alignment.TopCenter
                ) {
                    val containerModifier = if (spec.maxContentWidth != Dp.Unspecified) {
                        Modifier
                            .fillMaxHeight()
                            .widthIn(max = spec.maxContentWidth)
                            .fillMaxWidth()
                    } else {
                        Modifier.fillMaxSize()
                    }
                    Box(modifier = containerModifier) {
                        content(PaddingValues(horizontal = spec.horizontalPadding, vertical = 14.dp))
                    }
                }
            }
        }
    }

    if (spec.navigationMode == NavigationMode.PERMANENT_DRAWER) {
        PermanentNavigationDrawer(
            drawerContent = {
                PermanentDrawerSheet(
                    drawerContainerColor = EarnFlowColors.SurfaceDark,
                    modifier = Modifier.width(248.dp)
                ) {
                    SidebarDrawerContent(
                        logoPainter = logoPainter,
                        brandPrefix = brandPrefix,
                        brandAccent = brandAccent,
                        brandSubtitle = brandSubtitle,
                        navItems = navItems,
                        currentRoute = currentRoute,
                        onSelectRoute = onSelectRoute
                    )
                }
            },
            content = scaffoldBody
        )
    } else {
        ModalNavigationDrawer(
            drawerState = drawerState,
            drawerContent = {
                ModalDrawerSheet(
                    drawerContainerColor = EarnFlowColors.SurfaceDark,
                    modifier = Modifier.widthIn(min = 240.dp, max = 280.dp)
                ) {
                    SidebarDrawerContent(
                        logoPainter = logoPainter,
                        brandPrefix = brandPrefix,
                        brandAccent = brandAccent,
                        brandSubtitle = brandSubtitle,
                        navItems = navItems,
                        currentRoute = currentRoute,
                        onSelectRoute = { route ->
                            scope.launch { drawerState.close() }
                            onSelectRoute(route)
                        },
                        onCloseDrawer = { scope.launch { drawerState.close() } }
                    )
                }
            },
            content = scaffoldBody
        )
    }
}

@Composable
fun <T> ResponsiveGrid(
    items: List<T>,
    modifier: Modifier = Modifier,
    minColumns: Int = 1,
    itemContent: @Composable (T) -> Unit
) {
    val spec = LocalResponsiveSpec.current
    val columns = spec.gridColumns.coerceAtLeast(minColumns)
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
            fontSize = 10.sp,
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
