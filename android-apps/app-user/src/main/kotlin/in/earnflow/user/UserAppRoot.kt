package `in`.earnflow.user

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.painterResource
import `in`.earnflow.core.ui.EarnFlowColors
import `in`.earnflow.core.ui.EarnFlowWebAppController
import `in`.earnflow.core.ui.EarnFlowWebAppScreen

@Composable
fun UserAppRoot(controller: EarnFlowWebAppController) {
    EarnFlowWebAppScreen(
        controller = controller,
        splashLogo = painterResource(id = R.drawable.earnflow_logo),
        brandPrefix = "EarnFlow",
        brandAccent = ".in",
        splashSubtitle = "OFFICIAL 4-DIGIT USDT LOTTERY",
        isAdminTheme = false,
        backgroundColor = EarnFlowColors.Background
    )
}
