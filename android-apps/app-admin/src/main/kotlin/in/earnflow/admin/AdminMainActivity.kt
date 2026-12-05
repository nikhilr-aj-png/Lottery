package `in`.earnflow.admin

import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import `in`.earnflow.core.admin.AdminRepository
import `in`.earnflow.core.supabase.AuthRepository
import `in`.earnflow.core.supabase.EarnFlowSupabaseClient
import `in`.earnflow.core.ui.EarnFlowTheme

class AdminMainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.parseColor("#07090D")),
            navigationBarStyle = SystemBarStyle.dark(Color.parseColor("#07090D"))
        )

        val supabase = EarnFlowSupabaseClient.create(applicationContext, "admin")
        val authRepo = AuthRepository(supabase)
        val adminRepo = AdminRepository(supabase)

        val factory = object : ViewModelProvider.Factory {
            @Suppress("UNCHECKED_CAST")
            override fun <T : ViewModel> create(modelClass: Class<T>): T {
                return AdminViewModel(authRepo, adminRepo) as T
            }
        }
        val viewModel = ViewModelProvider(this, factory)[AdminViewModel::class.java]

        setContent {
            EarnFlowTheme {
                AdminAppRoot(viewModel = viewModel)
            }
        }
    }
}
