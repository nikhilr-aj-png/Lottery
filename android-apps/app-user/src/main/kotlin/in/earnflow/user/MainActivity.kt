package `in`.earnflow.user

import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import `in`.earnflow.core.ui.EarnFlowTheme
import `in`.earnflow.core.ui.EarnFlowWebAppController

class MainActivity : ComponentActivity() {
    private val webController = EarnFlowWebAppController()

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.parseColor("#0B0F19")),
            navigationBarStyle = SystemBarStyle.dark(Color.parseColor("#07090D"))
        )

        handleIncomingIntent(intent)

        setContent {
            EarnFlowTheme {
                UserAppRoot(controller = webController)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        val dataUri = intent?.data ?: return
        if (dataUri.scheme.equals("in.earnflow.user", ignoreCase = true) &&
            dataUri.host.equals("login-callback", ignoreCase = true)
        ) {
            webController.deliverDeepLink(dataUri.toString())
        }
    }
}
