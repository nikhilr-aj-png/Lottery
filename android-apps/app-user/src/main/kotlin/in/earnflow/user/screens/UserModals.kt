package `in`.earnflow.user.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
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
import androidx.compose.material.icons.filled.AlternateEmail
import androidx.compose.material.icons.filled.ArrowForward
import androidx.compose.material.icons.filled.Casino
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.ErrorOutline
import androidx.compose.material.icons.filled.Key
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Mail
import androidx.compose.material.icons.filled.NotificationsNone
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Shield
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.model.UserNotification
import `in`.earnflow.core.ui.EarnFlowColors
import `in`.earnflow.core.ui.EarnFlowFormatters
import `in`.earnflow.core.ui.EarnFlowInputField
import `in`.earnflow.core.ui.FourDigitDialBox
import `in`.earnflow.core.ui.GoldActionButton
import `in`.earnflow.core.ui.GoogleLogoIcon
import `in`.earnflow.core.ui.LocalResponsiveSpec
import `in`.earnflow.core.ui.StatusPill
import `in`.earnflow.user.R
import `in`.earnflow.user.UserUiState
import java.util.Locale
import kotlin.random.Random

@Composable
fun WebsiteAuthModal(
    state: UserUiState,
    onDismiss: () -> Unit,
    onSignIn: (String, String) -> Unit,
    onGoogleSignIn: () -> Unit,
    onUsernameChange: (String) -> Unit,
    onRequestSignup: (String, String, String) -> Unit,
    onVerifySignupOtp: (String) -> Unit,
    onResendOtp: () -> Unit,
    onResetSignup: () -> Unit,
    onRequestRecovery: (String) -> Unit,
    onCompleteRecovery: (String, String, String) -> Unit,
    onResetRecovery: () -> Unit
) {
    val spec = LocalResponsiveSpec.current
    var authMode by remember { mutableStateOf("login") } // "login" | "signup" | "forgot"

    var loginEmail by remember { mutableStateOf("") }
    var loginPassword by remember { mutableStateOf("") }
    var showLoginPwd by remember { mutableStateOf(false) }

    var signupEmail by remember { mutableStateOf("") }
    var signupUsername by remember { mutableStateOf("") }
    var signupPassword by remember { mutableStateOf("") }
    var showSignupPwd by remember { mutableStateOf(false) }
    var signupOtpCode by remember { mutableStateOf("") }

    var forgotEmail by remember { mutableStateOf("") }
    var forgotOtpCode by remember { mutableStateOf("") }
    var newPassword by remember { mutableStateOf("") }
    var confirmPassword by remember { mutableStateOf("") }
    var showNewPwd by remember { mutableStateOf(false) }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = if (spec.isUltraCompact) 10.dp else 16.dp),
            contentAlignment = Alignment.Center
        ) {
            Surface(
                modifier = Modifier
                    .widthIn(max = 550.dp)
                    .fillMaxWidth()
                    .heightIn(max = 720.dp),
                shape = RoundedCornerShape(20.dp),
                color = EarnFlowColors.SurfaceModal,
                border = BorderStroke(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.3f))
            ) {
                Column(modifier = Modifier.fillMaxWidth()) {
                    // Header matching AuthModal.tsx lines 540-571
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(
                                Brush.verticalGradient(
                                    listOf(EarnFlowColors.SurfaceElevated, EarnFlowColors.SurfaceModal)
                                )
                            )
                            .padding(horizontal = if (spec.isUltraCompact) 14.dp else 20.dp, vertical = 14.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                                modifier = Modifier.weight(1f)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(36.dp)
                                        .clip(CircleShape)
                                        .border(1.dp, EarnFlowColors.GoldPrimary.copy(alpha = 0.4f), CircleShape)
                                ) {
                                    Image(
                                        painter = painterResource(id = R.drawable.earnflow_logo),
                                        contentDescription = "EarnFlow.in",
                                        modifier = Modifier.fillMaxSize(),
                                        contentScale = ContentScale.Crop
                                    )
                                }
                                Column {
                                    Text(
                                        text = when (authMode) {
                                            "forgot" -> if (state.recoveryStep == 1) "Reset Your Password" else "Enter OTP & Set New Password"
                                            "signup" -> if (state.signupStep == 2) "Verify Your Email OTP" else "Create VIP Account"
                                            else -> "Sign In to EarnFlow.in"
                                        },
                                        fontWeight = FontWeight.Bold,
                                        fontSize = if (spec.isUltraCompact) 14.sp else 16.sp,
                                        color = Color.White,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                    Text(
                                        text = when {
                                            authMode == "forgot" && state.recoveryStep == 1 -> "Step 1 of 2: Enter registered email"
                                            authMode == "forgot" -> "Step 2 of 2: Verify code & new password"
                                            authMode == "signup" && state.signupStep == 2 -> "Step 2 of 2: OTP Verification"
                                            else -> "USDT Secure Lottery Platform"
                                        },
                                        fontSize = 11.sp,
                                        color = EarnFlowColors.TextWarmMuted
                                    )
                                }
                            }
                            Surface(
                                color = Color(0xFF191F2C),
                                shape = RoundedCornerShape(10.dp),
                                modifier = Modifier
                                    .size(30.dp)
                                    .clip(RoundedCornerShape(10.dp))
                                    .clickable(onClick = onDismiss)
                            ) {
                                Box(contentAlignment = Alignment.Center) {
                                    Icon(Icons.Default.Close, contentDescription = "Close", tint = EarnFlowColors.TextMuted, modifier = Modifier.size(16.dp))
                                }
                            }
                        }
                    }
                    HorizontalDivider(color = Color(0xFF1E232F))

                    // Two-tab Gold Gradient Switcher (AuthModal.tsx lines 574-601)
                    if (authMode != "forgot") {
                        Surface(
                            color = EarnFlowColors.BaseWell,
                            shape = RoundedCornerShape(12.dp),
                            border = BorderStroke(1.dp, Color(0xFF1E232F)),
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = if (spec.isUltraCompact) 14.dp else 20.dp)
                                .padding(top = 12.dp)
                        ) {
                            Row(
                                modifier = Modifier.padding(4.dp),
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                listOf("login" to "Sign In", "signup" to "Create Account").forEach { (key, title) ->
                                    val selected = authMode == key
                                    Box(
                                        modifier = Modifier
                                            .weight(1f)
                                            .clip(RoundedCornerShape(9.dp))
                                            .background(
                                                if (selected) {
                                                    Brush.horizontalGradient(listOf(EarnFlowColors.GoldPrimary, EarnFlowColors.GoldSecondary))
                                                } else {
                                                    Brush.horizontalGradient(listOf(Color.Transparent, Color.Transparent))
                                                }
                                            )
                                            .clickable {
                                                onDismiss // no-op
                                                authMode = key
                                                onResetSignup()
                                                onResetRecovery()
                                            }
                                            .padding(vertical = 8.dp),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Text(
                                            text = title,
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.Bold,
                                            color = if (selected) EarnFlowColors.BaseWell else EarnFlowColors.TextMuted
                                        )
                                    }
                                }
                            }
                        }
                    }

                    // Body
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState())
                            .padding(horizontal = if (spec.isUltraCompact) 14.dp else 20.dp, vertical = 14.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        if (!state.authError.isNullOrBlank()) {
                            Surface(
                                color = Color(0x66450A0A),
                                shape = RoundedCornerShape(12.dp),
                                border = BorderStroke(1.dp, EarnFlowColors.Danger.copy(alpha = 0.45f)),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Row(
                                    modifier = Modifier.padding(10.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Icon(Icons.Default.ErrorOutline, contentDescription = null, tint = Color(0xFFFCA5A5), modifier = Modifier.size(16.dp))
                                    Text(state.authError, color = Color(0xFFFCA5A5), fontSize = 12.sp)
                                }
                            }
                        }

                        if ((authMode == "login") || (authMode == "signup" && state.signupStep == 1)) {
                            OutlinedButton(
                                onClick = onGoogleSignIn,
                                enabled = !state.isBusy,
                                modifier = Modifier.fillMaxWidth().height(44.dp),
                                shape = RoundedCornerShape(12.dp),
                                border = BorderStroke(1.dp, Color(0xFF2D374D)),
                                colors = ButtonDefaults.outlinedButtonColors(
                                    containerColor = Color(0xFF171C28),
                                    contentColor = Color.White
                                )
                            ) {
                                GoogleLogoIcon()
                                Spacer(Modifier.width(10.dp))
                                Text("Continue with Google", fontSize = 12.sp, fontWeight = FontWeight.Bold)
                            }

                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                HorizontalDivider(modifier = Modifier.weight(1f), color = Color(0xFF1E232F))
                                Text(
                                    text = if (authMode == "login") "OR WITH EMAIL & PASSWORD" else "OR CREATE WITH EMAIL & USER ID",
                                    fontSize = 9.5.sp,
                                    fontFamily = FontFamily.Monospace,
                                    color = EarnFlowColors.TextDim
                                )
                                HorizontalDivider(modifier = Modifier.weight(1f), color = Color(0xFF1E232F))
                            }
                        }

                        when (authMode) {
                            "login" -> {
                                EarnFlowInputField(
                                    value = loginEmail,
                                    onValueChange = { loginEmail = it },
                                    label = "Email Address",
                                    placeholder = "name@example.com",
                                    leadingIcon = Icons.Default.Mail,
                                    keyboardType = KeyboardType.Email
                                )
                                EarnFlowInputField(
                                    value = loginPassword,
                                    onValueChange = { loginPassword = it },
                                    label = "Password",
                                    placeholder = "••••••••",
                                    leadingIcon = Icons.Default.Lock,
                                    isPassword = true,
                                    passwordVisible = showLoginPwd,
                                    onTogglePassword = { showLoginPwd = !showLoginPwd }
                                )
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.End
                                ) {
                                    TextButton(onClick = { authMode = "forgot" }) {
                                        Text("Forgot Password?", color = EarnFlowColors.GoldPrimary, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                                    }
                                }
                                GoldActionButton(
                                    text = if (state.isBusy) "Signing In..." else "Sign In",
                                    enabled = !state.isBusy,
                                    onClick = { onSignIn(loginEmail, loginPassword) },
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }

                            "signup" -> {
                                if (state.signupStep == 1) {
                                    EarnFlowInputField(
                                        value = signupEmail,
                                        onValueChange = { signupEmail = it },
                                        label = "Email Address (For OTP Verification)",
                                        placeholder = "name@example.com",
                                        leadingIcon = Icons.Default.Mail,
                                        keyboardType = KeyboardType.Email
                                    )
                                    EarnFlowInputField(
                                        value = signupUsername,
                                        onValueChange = {
                                            signupUsername = it
                                            onUsernameChange(it)
                                        },
                                        label = "User ID / Username (a-z, 0-9, _)",
                                        placeholder = "e.g. Satoshi_99",
                                        leadingIcon = Icons.Default.AlternateEmail,
                                        borderColor = when (state.usernameStatus) {
                                            "valid" -> EarnFlowColors.Emerald
                                            "invalid" -> EarnFlowColors.Danger
                                            else -> EarnFlowColors.BorderControl
                                        },
                                        trailingContent = {
                                            when (state.usernameStatus) {
                                                "checking" -> CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp, color = EarnFlowColors.GoldPrimary)
                                                "valid" -> Icon(Icons.Default.CheckCircle, contentDescription = null, tint = EarnFlowColors.Emerald, modifier = Modifier.size(17.dp))
                                                "invalid" -> Icon(Icons.Default.ErrorOutline, contentDescription = null, tint = EarnFlowColors.Danger, modifier = Modifier.size(17.dp))
                                            }
                                        }
                                    )
                                    if (state.usernameMsg.isNotBlank()) {
                                        Text(
                                            text = state.usernameMsg,
                                            fontSize = 10.5.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = when (state.usernameStatus) {
                                                "valid" -> EarnFlowColors.Emerald
                                                "invalid" -> Color(0xFFF87171)
                                                else -> EarnFlowColors.TextWarmMuted
                                            }
                                        )
                                    }
                                    EarnFlowInputField(
                                        value = signupPassword,
                                        onValueChange = { signupPassword = it },
                                        label = "Password (Min. 8 characters)",
                                        placeholder = "••••••••",
                                        leadingIcon = Icons.Default.Lock,
                                        isPassword = true,
                                        passwordVisible = showSignupPwd,
                                        onTogglePassword = { showSignupPwd = !showSignupPwd }
                                    )
                                    GoldActionButton(
                                        text = if (state.isBusy) "Sending OTP..." else "Next: Verify Email OTP →",
                                        enabled = !state.isBusy && state.usernameStatus != "checking" && state.usernameStatus != "invalid",
                                        onClick = { onRequestSignup(signupEmail, signupUsername, signupPassword) },
                                        modifier = Modifier.fillMaxWidth()
                                    )
                                } else {
                                    // Signup Step 2 OTP Card (AuthModal.tsx lines 1137-1215)
                                    Surface(
                                        color = EarnFlowColors.SurfaceElevated,
                                        shape = RoundedCornerShape(14.dp),
                                        border = BorderStroke(1.dp, EarnFlowColors.BorderControl),
                                        modifier = Modifier.fillMaxWidth()
                                    ) {
                                        Column(
                                            modifier = Modifier.padding(14.dp),
                                            horizontalAlignment = Alignment.CenterHorizontally,
                                            verticalArrangement = Arrangement.spacedBy(4.dp)
                                        ) {
                                            Box(
                                                modifier = Modifier
                                                    .size(38.dp)
                                                    .clip(CircleShape)
                                                    .background(EarnFlowColors.Emerald.copy(alpha = 0.16f)),
                                                contentAlignment = Alignment.Center
                                            ) {
                                                Icon(Icons.Default.Key, contentDescription = null, tint = EarnFlowColors.Emerald, modifier = Modifier.size(18.dp))
                                            }
                                            Text("6-Digit OTP Sent to Email", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = Color.White)
                                            Text(state.signupPendingEmail, fontSize = 11.sp, fontFamily = FontFamily.Monospace, color = EarnFlowColors.Emerald)
                                            Text("User ID: @${state.signupPendingUsername}", fontSize = 10.sp, color = EarnFlowColors.TextWarmMuted)
                                        }
                                    }
                                    OtpCodeBox(
                                        value = signupOtpCode,
                                        onValueChange = { signupOtpCode = it },
                                        label = "Enter 6-Digit Verification Code"
                                    )
                                    GoldActionButton(
                                        text = if (state.isBusy) "Verifying..." else "Verify & Complete Registration",
                                        enabled = !state.isBusy && signupOtpCode.length >= 6,
                                        onClick = { onVerifySignupOtp(signupOtpCode) },
                                        modifier = Modifier.fillMaxWidth()
                                    )
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween
                                    ) {
                                        TextButton(onClick = onResetSignup) {
                                            Text("← Edit Details", color = EarnFlowColors.TextWarmMuted, fontSize = 11.sp)
                                        }
                                        TextButton(
                                            enabled = state.otpCooldownSeconds <= 0 && !state.isBusy,
                                            onClick = onResendOtp
                                        ) {
                                            Text(
                                                text = if (state.otpCooldownSeconds > 0) "Resend in ${state.otpCooldownSeconds}s" else "Resend Code",
                                                color = if (state.otpCooldownSeconds <= 0) EarnFlowColors.GoldPrimary else EarnFlowColors.TextDim,
                                                fontSize = 11.sp,
                                                fontWeight = FontWeight.Bold
                                            )
                                        }
                                    }
                                }
                            }

                            else -> {
                                if (state.recoveryStep == 1) {
                                    Surface(
                                        color = EarnFlowColors.GoldAmber500.copy(alpha = 0.1f),
                                        shape = RoundedCornerShape(12.dp),
                                        border = BorderStroke(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.28f))
                                    ) {
                                        Text(
                                            text = "Enter the email registered with your account. A 6-digit OTP verification code will be sent to your inbox to reset your password.",
                                            fontSize = 11.5.sp,
                                            color = Color(0xFFFDE68A),
                                            modifier = Modifier.padding(12.dp)
                                        )
                                    }
                                    EarnFlowInputField(
                                        value = forgotEmail,
                                        onValueChange = { forgotEmail = it },
                                        label = "Registered Email Address",
                                        placeholder = "name@example.com",
                                        leadingIcon = Icons.Default.Mail,
                                        keyboardType = KeyboardType.Email
                                    )
                                    GoldActionButton(
                                        text = if (state.isBusy) "Sending Reset OTP..." else "Send 6-Digit Reset OTP",
                                        enabled = !state.isBusy,
                                        onClick = { onRequestRecovery(forgotEmail) },
                                        modifier = Modifier.fillMaxWidth()
                                    )
                                } else {
                                    Surface(
                                        color = EarnFlowColors.Emerald.copy(alpha = 0.1f),
                                        shape = RoundedCornerShape(12.dp),
                                        border = BorderStroke(1.dp, EarnFlowColors.Emerald.copy(alpha = 0.28f))
                                    ) {
                                        Text(
                                            text = "6-digit verification code sent to ${state.recoveryPendingEmail}. Enter the code and your new password below.",
                                            fontSize = 11.5.sp,
                                            color = EarnFlowColors.EmeraldBright,
                                            modifier = Modifier.padding(12.dp)
                                        )
                                    }
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Text("6-Digit Verification Code", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = EarnFlowColors.TextMuted)
                                        TextButton(
                                            enabled = state.recoveryCooldownSeconds <= 0 && !state.isBusy,
                                            onClick = { onRequestRecovery(state.recoveryPendingEmail) }
                                        ) {
                                            Text(
                                                text = if (state.recoveryCooldownSeconds > 0) "Resend in ${state.recoveryCooldownSeconds}s" else "Resend Code",
                                                color = if (state.recoveryCooldownSeconds <= 0) EarnFlowColors.GoldPrimary else EarnFlowColors.TextDim,
                                                fontSize = 11.sp
                                            )
                                        }
                                    }
                                    OtpCodeBox(
                                        value = forgotOtpCode,
                                        onValueChange = { forgotOtpCode = it },
                                        label = ""
                                    )
                                    EarnFlowInputField(
                                        value = newPassword,
                                        onValueChange = { newPassword = it },
                                        label = "New Password (min 8 characters)",
                                        placeholder = "••••••••",
                                        leadingIcon = Icons.Default.Lock,
                                        isPassword = true,
                                        passwordVisible = showNewPwd,
                                        onTogglePassword = { showNewPwd = !showNewPwd }
                                    )
                                    EarnFlowInputField(
                                        value = confirmPassword,
                                        onValueChange = { confirmPassword = it },
                                        label = "Confirm New Password",
                                        placeholder = "••••••••",
                                        leadingIcon = Icons.Default.Lock,
                                        isPassword = true,
                                        passwordVisible = showNewPwd,
                                        onTogglePassword = { showNewPwd = !showNewPwd }
                                    )
                                    GoldActionButton(
                                        text = if (state.isBusy) "Resetting Password..." else "Confirm & Reset Password",
                                        enabled = !state.isBusy,
                                        onClick = { onCompleteRecovery(forgotOtpCode, newPassword, confirmPassword) },
                                        modifier = Modifier.fillMaxWidth()
                                    )
                                }
                                TextButton(
                                    onClick = {
                                        onResetRecovery()
                                        authMode = "login"
                                    },
                                    modifier = Modifier.align(Alignment.CenterHorizontally)
                                ) {
                                    Text("← Back to Sign In", color = EarnFlowColors.TextMuted, fontSize = 12.sp)
                                }
                            }
                        }

                        HorizontalDivider(color = Color(0x991E232F))
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = "Link your TRC-20 USDT wallet in Profile after sign in.",
                                fontSize = 10.5.sp,
                                color = EarnFlowColors.TextDim,
                                modifier = Modifier.weight(1f)
                            )
                            Spacer(Modifier.width(8.dp))
                            OutlinedButton(
                                onClick = onDismiss,
                                shape = RoundedCornerShape(8.dp),
                                border = BorderStroke(1.dp, EarnFlowColors.BorderControl),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp)
                            ) {
                                Text("Cancel", fontSize = 11.sp, color = EarnFlowColors.TextWarmMuted)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun OtpCodeBox(
    value: String,
    onValueChange: (String) -> Unit,
    label: String
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (label.isNotBlank()) {
            Text(
                text = label,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                color = EarnFlowColors.TextMuted,
                modifier = Modifier.fillMaxWidth(),
                textAlign = TextAlign.Center
            )
        }
        OutlinedTextField(
            value = value,
            onValueChange = { onValueChange(it.filter(Char::isDigit).take(6)) },
            placeholder = {
                Text(
                    "123456",
                    modifier = Modifier.fillMaxWidth(),
                    textAlign = TextAlign.Center,
                    color = EarnFlowColors.TextDim,
                    letterSpacing = 6.sp
                )
            },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            singleLine = true,
            textStyle = androidx.compose.ui.text.TextStyle(
                color = EarnFlowColors.GoldPrimary,
                fontFamily = FontFamily.Monospace,
                fontWeight = FontWeight.Black,
                fontSize = 22.sp,
                letterSpacing = 6.sp,
                textAlign = TextAlign.Center
            ),
            shape = RoundedCornerShape(12.dp),
            colors = OutlinedTextFieldDefaults.colors(
                focusedContainerColor = EarnFlowColors.BaseWell,
                unfocusedContainerColor = EarnFlowColors.BaseWell,
                focusedBorderColor = EarnFlowColors.GoldPrimary,
                unfocusedBorderColor = EarnFlowColors.GoldSecondary.copy(alpha = 0.4f)
            ),
            modifier = Modifier.fillMaxWidth()
        )
    }
}

@Composable
fun UsernameSetupDialog(
    suggestedEmailPrefix: String,
    state: UserUiState,
    onUsernameChange: (String) -> Unit,
    onConfirmUsername: (String) -> Unit
) {
    val cleanSuggested = remember(suggestedEmailPrefix) {
        suggestedEmailPrefix.substringBefore('@').replace(Regex("[^a-zA-Z0-9_]"), "").take(16)
    }
    var username by remember(cleanSuggested) { mutableStateOf(cleanSuggested) }

    Dialog(
        onDismissRequest = {},
        properties = DialogProperties(usePlatformDefaultWidth = false, dismissOnBackPress = false, dismissOnClickOutside = false)
    ) {
        Box(
            modifier = Modifier.fillMaxWidth().padding(16.dp),
            contentAlignment = Alignment.Center
        ) {
            Surface(
                modifier = Modifier.widthIn(max = 460.dp).fillMaxWidth(),
                shape = RoundedCornerShape(22.dp),
                color = EarnFlowColors.SurfaceModal,
                border = BorderStroke(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.35f))
            ) {
                Column(
                    modifier = Modifier.padding(20.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Box(
                            modifier = Modifier
                                .size(46.dp)
                                .clip(RoundedCornerShape(14.dp))
                                .background(EarnFlowColors.GoldSecondary.copy(alpha = 0.15f))
                                .border(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.3f), RoundedCornerShape(14.dp)),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(Icons.Default.Person, contentDescription = null, tint = EarnFlowColors.GoldPrimary)
                        }
                        Column {
                            Text(
                                "1ST SETUP 100% FREE LIFETIME",
                                fontSize = 10.sp,
                                fontFamily = FontFamily.Monospace,
                                fontWeight = FontWeight.Bold,
                                color = EarnFlowColors.GoldSecondary
                            )
                            Text("Choose Player User ID", fontSize = 19.sp, fontWeight = FontWeight.Black, color = Color.White)
                        }
                    }
                    Text(
                        "Welcome to EarnFlow.in! Choose your official player User ID. This handle appears on your tickets, leaderboard, and prize payouts.",
                        fontSize = 12.sp,
                        color = EarnFlowColors.TextWarmMuted
                    )
                    EarnFlowInputField(
                        value = username,
                        onValueChange = {
                            val filtered = it.replace(Regex("^@\\s*"), "").replace(Regex("[^a-zA-Z0-9_]"), "").take(20)
                            username = filtered
                            onUsernameChange(filtered)
                        },
                        label = "Player User ID / Username",
                        placeholder = "lucky_winner",
                        leadingIcon = Icons.Default.AlternateEmail
                    )
                    if (state.usernameMsg.isNotBlank()) {
                        Text(
                            state.usernameMsg,
                            fontSize = 11.sp,
                            color = if (state.usernameStatus == "valid") EarnFlowColors.Emerald else EarnFlowColors.Danger
                        )
                    }
                    Surface(
                        color = EarnFlowColors.GoldAmber500.copy(alpha = 0.12f),
                        shape = RoundedCornerShape(12.dp),
                        border = BorderStroke(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.35f))
                    ) {
                        Text(
                            "Lifetime Policy: Your 1st User ID setup is 100% FREE Lifetime. Later username edits cost 5.00 USDT.",
                            fontSize = 11.sp,
                            color = Color(0xFFFDE68A),
                            modifier = Modifier.padding(10.dp)
                        )
                    }
                    GoldActionButton(
                        text = if (state.isBusy) "Saving..." else "Confirm & Save User ID",
                        enabled = !state.isBusy && username.length >= 3 && state.usernameStatus != "invalid",
                        onClick = { onConfirmUsername(username) },
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        }
    }
}

@Composable
fun WebsiteTicketModal(
    event: LotteryEvent,
    takenNumbers: Set<String>,
    walletBalance: Double,
    nowMs: Long,
    isBusy: Boolean,
    onDismiss: () -> Unit,
    onConfirmPurchase: (List<String>) -> Unit
) {
    val spec = LocalResponsiveSpec.current

    fun unsoldRandom(exclude: Set<String> = emptySet()): String {
        repeat(200) {
            val code = String.format(Locale.US, "%04d", Random.nextInt(0, 10000))
            if (!takenNumbers.contains(code) && !exclude.contains(code)) return code
        }
        return "7429"
    }

    val initialCode = remember(event.id) { unsoldRandom() }
    val digits = remember(event.id) {
        mutableStateListOf(
            initialCode[0].toString(),
            initialCode[1].toString(),
            initialCode[2].toString(),
            initialCode[3].toString()
        )
    }
    var activeSlot by remember { mutableIntStateOf(0) }
    val stagedTickets = remember(event.id) { mutableStateListOf<String>() }

    val currentNumberStr = digits.joinToString("")
    val isCurrentSold = takenNumbers.contains(currentNumberStr)
    val isAlreadyStaged = stagedTickets.contains(currentNumberStr)
    val totalCost = stagedTickets.size * event.ticketPrice
    val hasEnoughBalance = walletBalance >= totalCost && totalCost > 0.0

    fun handleKeypadPress(num: Int) {
        digits[activeSlot] = num.toString()
        activeSlot = (activeSlot + 1) % 4
    }

    fun handleBackspace() {
        digits[activeSlot] = "0"
        activeSlot = if (activeSlot == 0) 3 else activeSlot - 1
    }

    fun handleQuickPick() {
        val code = unsoldRandom(stagedTickets.toSet())
        for (i in 0..3) digits[i] = code[i].toString()
    }

    fun handleAddCurrent() {
        if (isCurrentSold || isAlreadyStaged) return
        stagedTickets.add(currentNumberStr)
        val next = unsoldRandom(stagedTickets.toSet())
        for (i in 0..3) digits[i] = next[i].toString()
    }

    fun handleBulkAdd(count: Int) {
        val used = stagedTickets.toMutableSet()
        repeat(count) {
            val code = unsoldRandom(used)
            used.add(code)
            stagedTickets.add(code)
        }
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Surface(
            modifier = Modifier.fillMaxSize(),
            color = Color(0xFF07090E)
        ) {
            Column(modifier = Modifier.fillMaxSize()) {
                // Sticky Full-Screen Header (TicketModal.tsx lines 122-159)
                Surface(
                    color = EarnFlowColors.BaseWell,
                    border = BorderStroke(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.25f)),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = spec.headerHorizontalPadding, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                StatusPill(
                                    text = "● LIVE ${EarnFlowFormatters.countdown(event.drawTime, nowMs)}",
                                    containerColor = EarnFlowColors.Emerald.copy(alpha = 0.14f),
                                    contentColor = EarnFlowColors.EmeraldBright
                                )
                                Text(
                                    text = "Stake: ${EarnFlowFormatters.usdt(event.ticketPrice)}",
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = 11.sp,
                                    color = EarnFlowColors.TextWarmMuted
                                )
                            }
                            Spacer(Modifier.height(3.dp))
                            Text(
                                text = "${event.title} Tickets",
                                fontWeight = FontWeight.ExtraBold,
                                fontSize = if (spec.isUltraCompact) 14.sp else 17.sp,
                                color = Color.White,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            if (spec.widthDp >= 640) {
                                Surface(
                                    color = Color(0xFF121721),
                                    shape = RoundedCornerShape(10.dp),
                                    border = BorderStroke(1.dp, EarnFlowColors.BorderSlate)
                                ) {
                                    Text(
                                        text = "Balance: ${EarnFlowFormatters.usdt(walletBalance)}",
                                        fontSize = 11.sp,
                                        fontFamily = FontFamily.Monospace,
                                        color = EarnFlowColors.PurpleSoft,
                                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp)
                                    )
                                }
                            }
                            Surface(
                                color = Color(0xFF1A2232),
                                shape = RoundedCornerShape(10.dp),
                                modifier = Modifier
                                    .size(34.dp)
                                    .clip(RoundedCornerShape(10.dp))
                                    .clickable(onClick = onDismiss)
                            ) {
                                Box(contentAlignment = Alignment.Center) {
                                    Icon(Icons.Default.Close, contentDescription = "Close", tint = EarnFlowColors.TextMuted, modifier = Modifier.size(18.dp))
                                }
                            }
                        }
                    }
                }

                // Body: 2 Columns >= 1024dp, Stacked < 1024dp
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .verticalScroll(rememberScrollState())
                        .padding(spec.horizontalPadding),
                    verticalArrangement = Arrangement.spacedBy(16.dp)
                ) {
                    val keypadSection: @Composable () -> Unit = {
                        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            // 4 Dials Box
                            Surface(
                                color = EarnFlowColors.BaseWell,
                                shape = RoundedCornerShape(16.dp),
                                border = BorderStroke(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.22f))
                            ) {
                                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween
                                    ) {
                                        Text(
                                            text = "PICK YOUR 4 DIGITS (0000 - 9999)",
                                            fontSize = 10.sp,
                                            fontWeight = FontWeight.Bold,
                                            color = EarnFlowColors.TextWarmMuted
                                        )
                                        Text(
                                            text = "Slot ${activeSlot + 1} of 4",
                                            fontSize = 10.sp,
                                            fontFamily = FontFamily.Monospace,
                                            color = EarnFlowColors.Emerald
                                        )
                                    }

                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        val roman = listOf("Digit I", "Digit II", "Digit III", "Digit IV")
                                        for (i in 0..3) {
                                            FourDigitDialBox(
                                                label = roman[i],
                                                digit = digits[i],
                                                isActive = activeSlot == i,
                                                onClick = { activeSlot = i },
                                                modifier = Modifier.weight(1f)
                                            )
                                        }
                                    }

                                    if (isCurrentSold) {
                                        Surface(
                                            color = Color(0xB3450A0A),
                                            shape = RoundedCornerShape(10.dp),
                                            border = BorderStroke(1.dp, EarnFlowColors.Danger.copy(alpha = 0.5f))
                                        ) {
                                            Text(
                                                text = "#$currentNumberStr is ALREADY SOLD OUT! Change a digit or tap Quick Pick.",
                                                color = Color(0xFFFCA5A5),
                                                fontSize = 11.sp,
                                                modifier = Modifier.padding(10.dp)
                                            )
                                        }
                                    } else if (isAlreadyStaged) {
                                        Surface(
                                            color = EarnFlowColors.GoldAmber500.copy(alpha = 0.14f),
                                            shape = RoundedCornerShape(10.dp),
                                            border = BorderStroke(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.4f))
                                        ) {
                                            Text(
                                                text = "#$currentNumberStr is already staged in your order list.",
                                                color = EarnFlowColors.GoldSecondary,
                                                fontSize = 11.sp,
                                                modifier = Modifier.padding(10.dp)
                                            )
                                        }
                                    }

                                    HorizontalDivider(color = EarnFlowColors.BorderSubtle)
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        OutlinedButton(
                                            onClick = { handleQuickPick() },
                                            shape = RoundedCornerShape(10.dp),
                                            border = BorderStroke(1.dp, EarnFlowColors.GoldBorder)
                                        ) {
                                            Icon(Icons.Default.Casino, contentDescription = null, tint = EarnFlowColors.GoldPrimary, modifier = Modifier.size(14.dp))
                                            Spacer(Modifier.width(4.dp))
                                            Text("Quick Pick", fontSize = 11.sp, color = EarnFlowColors.GoldSecondary, fontWeight = FontWeight.Bold)
                                        }
                                        TextButton(onClick = { for (i in 0..3) digits[i] = "0" }) {
                                            Icon(Icons.Default.Refresh, contentDescription = null, tint = EarnFlowColors.TextWarmMuted, modifier = Modifier.size(13.dp))
                                            Spacer(Modifier.width(3.dp))
                                            Text("Reset", fontSize = 11.sp, color = EarnFlowColors.TextWarmMuted)
                                        }
                                        Spacer(Modifier.weight(1f))
                                        Button(
                                            onClick = { handleAddCurrent() },
                                            enabled = !isCurrentSold && !isAlreadyStaged,
                                            shape = RoundedCornerShape(10.dp),
                                            colors = ButtonDefaults.buttonColors(
                                                containerColor = EarnFlowColors.GoldSecondary,
                                                contentColor = Color(0xFF0B0E14)
                                            )
                                        ) {
                                            Text("+ Add [$currentNumberStr]", fontSize = 11.sp, fontWeight = FontWeight.ExtraBold)
                                        }
                                    }
                                }
                            }

                            // 3x4 Tactile Numeric Keypad (TicketModal.tsx lines 260-318)
                            Surface(
                                color = Color(0xFF10131A),
                                shape = RoundedCornerShape(16.dp),
                                border = BorderStroke(1.dp, EarnFlowColors.BorderSlate)
                            ) {
                                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text(
                                        text = "TACTILE NUMERIC KEYPAD",
                                        fontSize = 10.sp,
                                        fontWeight = FontWeight.Bold,
                                        color = EarnFlowColors.TextWarmMuted
                                    )
                                    val rows = listOf(
                                        listOf(1, 2, 3),
                                        listOf(4, 5, 6),
                                        listOf(7, 8, 9)
                                    )
                                    rows.forEach { r ->
                                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                            r.forEach { n ->
                                                Surface(
                                                    color = Color(0xFF191C22),
                                                    shape = RoundedCornerShape(12.dp),
                                                    border = BorderStroke(1.dp, Color(0xFF32353C)),
                                                    modifier = Modifier
                                                        .weight(1f)
                                                        .height(44.dp)
                                                        .clip(RoundedCornerShape(12.dp))
                                                        .clickable { handleKeypadPress(n) }
                                                ) {
                                                    Box(contentAlignment = Alignment.Center) {
                                                        Text("$n", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = Color.White)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Surface(
                                            color = Color(0xFF1A1218),
                                            shape = RoundedCornerShape(12.dp),
                                            border = BorderStroke(1.dp, EarnFlowColors.Danger.copy(alpha = 0.35f)),
                                            modifier = Modifier
                                                .weight(1f)
                                                .height(44.dp)
                                                .clip(RoundedCornerShape(12.dp))
                                                .clickable { handleBackspace() }
                                        ) {
                                            Box(contentAlignment = Alignment.Center) {
                                                Text("CLEAR", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = Color(0xFFFCA5A5))
                                            }
                                        }
                                        Surface(
                                            color = Color(0xFF191C22),
                                            shape = RoundedCornerShape(12.dp),
                                            border = BorderStroke(1.dp, Color(0xFF32353C)),
                                            modifier = Modifier
                                                .weight(1f)
                                                .height(44.dp)
                                                .clip(RoundedCornerShape(12.dp))
                                                .clickable { handleKeypadPress(0) }
                                        ) {
                                            Box(contentAlignment = Alignment.Center) {
                                                Text("0", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = Color.White)
                                            }
                                        }
                                        Surface(
                                            color = Color(0xFF1C1810),
                                            shape = RoundedCornerShape(12.dp),
                                            border = BorderStroke(1.dp, EarnFlowColors.GoldAmber500.copy(alpha = 0.4f)),
                                            modifier = Modifier
                                                .weight(1f)
                                                .height(44.dp)
                                                .clip(RoundedCornerShape(12.dp))
                                                .clickable { handleQuickPick() }
                                        ) {
                                            Box(contentAlignment = Alignment.Center) {
                                                Text("RNG", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = EarnFlowColors.GoldSecondary)
                                            }
                                        }
                                    }
                                    HorizontalDivider(color = EarnFlowColors.BorderSubtle)
                                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                                        OutlinedButton(
                                            onClick = { handleBulkAdd(5) },
                                            shape = RoundedCornerShape(8.dp),
                                            border = BorderStroke(1.dp, EarnFlowColors.Emerald.copy(alpha = 0.35f)),
                                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)
                                        ) {
                                            Text("+5 Quick Picks", fontSize = 10.5.sp, color = EarnFlowColors.Emerald, fontWeight = FontWeight.Bold)
                                        }
                                        Spacer(Modifier.width(8.dp))
                                        OutlinedButton(
                                            onClick = { handleBulkAdd(10) },
                                            shape = RoundedCornerShape(8.dp),
                                            border = BorderStroke(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.35f)),
                                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)
                                        ) {
                                            Text("+10 Quick Picks", fontSize = 10.5.sp, color = EarnFlowColors.GoldPrimary, fontWeight = FontWeight.Bold)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    val orderCartSection: @Composable () -> Unit = {
                        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            Surface(
                                color = EarnFlowColors.BaseWell,
                                shape = RoundedCornerShape(16.dp),
                                border = BorderStroke(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.25f))
                            ) {
                                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Text(
                                            text = "ACTIVE TICKET ORDER (${stagedTickets.size})",
                                            fontSize = 11.sp,
                                            fontWeight = FontWeight.Bold,
                                            color = Color.White
                                        )
                                        if (stagedTickets.isNotEmpty()) {
                                            TextButton(onClick = { stagedTickets.clear() }) {
                                                Text("Clear All", fontSize = 11.sp, color = EarnFlowColors.Danger)
                                            }
                                        }
                                    }

                                    if (stagedTickets.isEmpty()) {
                                        Text(
                                            text = "No tickets staged yet. Pick 4 digits and tap Add, or use +5/+10 Quick Picks.",
                                            fontSize = 12.sp,
                                            color = EarnFlowColors.TextWarmMuted,
                                            textAlign = TextAlign.Center,
                                            modifier = Modifier.fillMaxWidth().padding(vertical = 18.dp)
                                        )
                                    } else {
                                        stagedTickets.forEachIndexed { idx, code ->
                                            Surface(
                                                color = Color(0xFF121721),
                                                shape = RoundedCornerShape(12.dp),
                                                border = BorderStroke(1.dp, EarnFlowColors.BorderSlate)
                                            ) {
                                                Row(
                                                    modifier = Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 8.dp),
                                                    verticalAlignment = Alignment.CenterVertically,
                                                    horizontalArrangement = Arrangement.SpaceBetween
                                                ) {
                                                    Row(
                                                        verticalAlignment = Alignment.CenterVertically,
                                                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                                                    ) {
                                                        Text(
                                                            "#${String.format(Locale.US, "%02d", idx + 1)}",
                                                            fontSize = 10.sp,
                                                            fontFamily = FontFamily.Monospace,
                                                            color = EarnFlowColors.TextWarmMuted
                                                        )
                                                        code.forEach { ch ->
                                                            Box(
                                                                modifier = Modifier
                                                                    .size(24.dp)
                                                                    .clip(RoundedCornerShape(6.dp))
                                                                    .background(EarnFlowColors.BaseWell)
                                                                    .border(1.dp, EarnFlowColors.GoldSecondary.copy(alpha = 0.4f), RoundedCornerShape(6.dp)),
                                                                contentAlignment = Alignment.Center
                                                            ) {
                                                                Text(ch.toString(), fontWeight = FontWeight.ExtraBold, fontSize = 12.sp, color = EarnFlowColors.GoldPrimary)
                                                            }
                                                        }
                                                    }
                                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                                        Text("${event.ticketPrice} USDT", fontSize = 11.sp, fontFamily = FontFamily.Monospace, color = Color.White, fontWeight = FontWeight.Bold)
                                                        IconButton(
                                                            onClick = { stagedTickets.removeAt(idx) },
                                                            modifier = Modifier.size(24.dp)
                                                        ) {
                                                            Icon(Icons.Default.Delete, contentDescription = "Remove", tint = EarnFlowColors.TextWarmMuted, modifier = Modifier.size(14.dp))
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Settlement Checkout Box
                            Surface(
                                color = EarnFlowColors.SurfaceCard,
                                shape = RoundedCornerShape(16.dp),
                                border = BorderStroke(1.dp, EarnFlowColors.PurpleSoft.copy(alpha = 0.35f))
                            ) {
                                Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text(
                                        "USDT (TRC-20) SETTLEMENT",
                                        fontSize = 10.5.sp,
                                        fontFamily = FontFamily.Monospace,
                                        fontWeight = FontWeight.Bold,
                                        color = EarnFlowColors.PurpleSoft
                                    )
                                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                        Text("Tickets (${stagedTickets.size} × ${event.ticketPrice} USDT)", fontSize = 12.sp, color = EarnFlowColors.TextWarmMuted)
                                        Text(EarnFlowFormatters.usdt(totalCost), fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, color = Color.White)
                                    }
                                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                        Text("Your Wallet Balance", fontSize = 12.sp, color = EarnFlowColors.TextWarmMuted)
                                        Text(
                                            EarnFlowFormatters.usdt(walletBalance),
                                            fontFamily = FontFamily.Monospace,
                                            fontWeight = FontWeight.Bold,
                                            color = if (walletBalance >= totalCost) EarnFlowColors.Emerald else EarnFlowColors.Danger
                                        )
                                    }
                                    HorizontalDivider(color = EarnFlowColors.BorderSlate)
                                    GoldActionButton(
                                        text = when {
                                            isBusy -> "Purchasing Tickets..."
                                            stagedTickets.isEmpty() -> "Select At Least 1 Ticket"
                                            !hasEnoughBalance -> "Insufficient USDT Balance"
                                            else -> "Confirm & Buy ${stagedTickets.size} Ticket(s)"
                                        },
                                        enabled = !isBusy && stagedTickets.isNotEmpty() && hasEnoughBalance,
                                        onClick = { onConfirmPurchase(stagedTickets.toList()) },
                                        modifier = Modifier.fillMaxWidth()
                                    )
                                }
                            }
                        }
                    }

                    if (spec.widthDp >= 1024) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(20.dp),
                            verticalAlignment = Alignment.Top
                        ) {
                            Box(modifier = Modifier.weight(7f)) { keypadSection() }
                            Box(modifier = Modifier.weight(5f)) { orderCartSection() }
                        }
                    } else {
                        keypadSection()
                        orderCartSection()
                    }
                }
            }
        }
    }
}

@Composable
fun WebsiteNotificationsModal(
    notifications: List<UserNotification>,
    onDismiss: () -> Unit,
    onMarkRead: (String) -> Unit,
    onMarkAllRead: () -> Unit
) {
    val active = remember(notifications) { notifications.filter { !it.isCleared } }
    val unread = active.count { !it.isRead }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(
            modifier = Modifier.fillMaxWidth().padding(14.dp),
            contentAlignment = Alignment.Center
        ) {
            Surface(
                modifier = Modifier.widthIn(max = 520.dp).fillMaxWidth().heightIn(max = 620.dp),
                shape = RoundedCornerShape(18.dp),
                color = Color(0xFF0D1322),
                border = BorderStroke(1.dp, EarnFlowColors.BorderControl)
            ) {
                Column(modifier = Modifier.fillMaxWidth()) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(Color(0xFF12192B))
                            .padding(horizontal = 16.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text("Notification Center", fontWeight = FontWeight.Black, fontSize = 15.sp, color = Color.White)
                            if (unread > 0) {
                                StatusPill("$unread new", EarnFlowColors.GoldAmber500.copy(alpha = 0.2f), EarnFlowColors.GoldSecondary)
                            }
                        }
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            if (unread > 0) {
                                TextButton(onClick = onMarkAllRead) {
                                    Text("Mark all read", fontSize = 11.sp, color = EarnFlowColors.GoldSecondary)
                                }
                            }
                            IconButton(onClick = onDismiss) {
                                Icon(Icons.Default.Close, contentDescription = "Close", tint = EarnFlowColors.TextMuted)
                            }
                        }
                    }
                    HorizontalDivider(color = Color(0xFF222B3F))

                    Column(
                        modifier = Modifier
                            .weight(1f, fill = false)
                            .verticalScroll(rememberScrollState())
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        if (active.isEmpty()) {
                            Column(
                                modifier = Modifier.fillMaxWidth().padding(vertical = 28.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Icon(Icons.Default.NotificationsNone, contentDescription = null, tint = EarnFlowColors.TextDim, modifier = Modifier.size(32.dp))
                                Text("All caught up", fontWeight = FontWeight.Bold, color = Color.White, fontSize = 14.sp)
                                Text(
                                    "Broadcasts, transaction alerts, and draw updates appear here.",
                                    fontSize = 11.5.sp,
                                    color = EarnFlowColors.TextMuted,
                                    textAlign = TextAlign.Center
                                )
                            }
                        } else {
                            active.forEach { n ->
                                Surface(
                                    color = if (!n.isRead) EarnFlowColors.GoldAmber500.copy(alpha = 0.06f) else EarnFlowColors.SurfaceRecessed,
                                    shape = RoundedCornerShape(12.dp),
                                    border = BorderStroke(
                                        1.dp,
                                        if (!n.isRead) EarnFlowColors.GoldBorder else EarnFlowColors.BorderSubtle
                                    )
                                ) {
                                    Column(modifier = Modifier.fillMaxWidth().padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                                            StatusPill(
                                                text = (n.category ?: n.type).uppercase(Locale.US),
                                                containerColor = EarnFlowColors.SurfaceElevated,
                                                contentColor = EarnFlowColors.GoldSecondary
                                            )
                                            if (!n.isRead) {
                                                TextButton(onClick = { onMarkRead(n.id) }) {
                                                    Text("Mark Read", fontSize = 10.sp, color = EarnFlowColors.EmeraldBright)
                                                }
                                            }
                                        }
                                        Text(n.title, fontWeight = FontWeight.Bold, fontSize = 13.sp, color = Color.White)
                                        Text(n.message, fontSize = 11.5.sp, color = EarnFlowColors.TextMuted)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
