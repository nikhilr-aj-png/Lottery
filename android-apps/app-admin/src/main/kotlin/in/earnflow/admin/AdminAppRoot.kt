package `in`.earnflow.admin

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.painterResource
import `in`.earnflow.core.ui.EarnFlowColors
import `in`.earnflow.core.ui.EarnFlowWebAppController
import `in`.earnflow.core.ui.EarnFlowWebAppScreen

@Composable
fun AdminAppRoot(controller: EarnFlowWebAppController) {
    EarnFlowWebAppScreen(
        controller = controller,
        splashLogo = painterResource(id = R.drawable.admin_logo),
        brandPrefix = "EarnFlow",
        brandAccent = " Admin",
        splashSubtitle = "GOVERNANCE & TREASURY CONSOLE",
        isAdminTheme = true,
        backgroundColor = EarnFlowColors.SurfaceDark
    )
}
