package `in`.earnflow.user

import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import `in`.earnflow.core.supabase.AuthRepository
import `in`.earnflow.core.supabase.EarnFlowSupabaseClient
import `in`.earnflow.core.supabase.UserLotteryRepository
import `in`.earnflow.core.ui.EarnFlowTheme
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.handleDeeplinks

class MainActivity : ComponentActivity() {
    private lateinit var supabase: SupabaseClient
    private lateinit var viewModel: UserViewModel

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.parseColor("#0B0F19")),
            navigationBarStyle = SystemBarStyle.dark(Color.parseColor("#07090D"))
        )

        supabase = EarnFlowSupabaseClient.create(applicationContext, "user")
        val authRepo = AuthRepository(supabase)
        val lotteryRepo = UserLotteryRepository(supabase)

        val factory = object : ViewModelProvider.Factory {
            @Suppress("UNCHECKED_CAST")
            override fun <T : ViewModel> create(modelClass: Class<T>): T {
                return UserViewModel(authRepo, lotteryRepo) as T
            }
        }
        viewModel = ViewModelProvider(this, factory)[UserViewModel::class.java]

        supabase.handleDeeplinks(intent) {
            viewModel.onOAuthSessionRestored()
        }

        setContent {
            EarnFlowTheme {
                UserAppRoot(viewModel = viewModel)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (::supabase.isInitialized) {
            supabase.handleDeeplinks(intent) {
                if (::viewModel.isInitialized) {
                    viewModel.onOAuthSessionRestored()
                }
            }
        }
    }
}
