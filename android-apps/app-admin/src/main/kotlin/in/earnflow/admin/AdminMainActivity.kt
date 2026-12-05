package `in`.earnflow.admin

import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import `in`.earnflow.core.ui.EarnFlowTheme
import `in`.earnflow.core.ui.EarnFlowWebAppController

class AdminMainActivity : ComponentActivity() {
    private val webController = EarnFlowWebAppController()

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.parseColor("#07090D")),
            navigationBarStyle = SystemBarStyle.dark(Color.parseColor("#07090D"))
        )

        setContent {
            EarnFlowTheme {
                AdminAppRoot(controller = webController)
            }
        }
    }
}
