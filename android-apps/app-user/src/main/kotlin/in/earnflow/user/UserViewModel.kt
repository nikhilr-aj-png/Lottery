package `in`.earnflow.user

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import `in`.earnflow.core.model.DailyRewardStatus
import `in`.earnflow.core.model.DepositOrder
import `in`.earnflow.core.model.LeaderboardEntry
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.model.LotteryTicket
import `in`.earnflow.core.model.LotteryWallet
import `in`.earnflow.core.model.ReferralEntry
import `in`.earnflow.core.model.ReferralRewardEntry
import `in`.earnflow.core.model.SupportTicket
import `in`.earnflow.core.model.UserNotification
import `in`.earnflow.core.model.UserProfile
import `in`.earnflow.core.model.VipPlanOption
import `in`.earnflow.core.model.WalletLedgerEntry
import `in`.earnflow.core.model.WithdrawalRequest
import `in`.earnflow.core.supabase.AuthRepository
import `in`.earnflow.core.supabase.UserLotteryRepository
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class UserUiState(
    val authLoading: Boolean = true,
    val isAuthenticated: Boolean = false,
    val profile: UserProfile? = null,
    val wallet: LotteryWallet = LotteryWallet(),
    val events: List<LotteryEvent> = emptyList(),
    val tickets: List<LotteryTicket> = emptyList(),
    val ledger: List<WalletLedgerEntry> = emptyList(),
    val deposits: List<DepositOrder> = emptyList(),
    val withdrawals: List<WithdrawalRequest> = emptyList(),
    val notifications: List<UserNotification> = emptyList(),
    val supportTickets: List<SupportTicket> = emptyList(),
    val leaderboard: List<LeaderboardEntry> = emptyList(),
    val referrals: List<ReferralEntry> = emptyList(),
    val referralRewards: List<ReferralRewardEntry> = emptyList(),
    val dailyReward: DailyRewardStatus = DailyRewardStatus(),
    val serverTimeOffsetMs: Long = 0L,
    val currentTimeMs: Long = System.currentTimeMillis(),
    val takenTicketsForSelected: Set<String> = emptySet(),
    val isBusy: Boolean = false,
    val authError: String? = null,
    val signupStep: Int = 1,
    val signupPendingEmail: String = "",
    val signupPendingUsername: String = "",
    val recoveryStep: Int = 1,
    val recoveryPendingEmail: String = "",
    val otpCooldownSeconds: Int = 0,
    val recoveryCooldownSeconds: Int = 0,
    val usernameStatus: String = "idle", // "idle" | "checking" | "valid" | "invalid"
    val usernameMsg: String = "",
    val soundEnabled: Boolean = true,
    val vipPlans: List<VipPlanOption> = listOf(
        VipPlanOption("1_month", "1 Month VIP", 1, 25.0, 0),
        VipPlanOption("3_months", "3 Months VIP", 3, 67.5, 10),
        VipPlanOption("6_months", "6 Months VIP", 6, 120.0, 20),
        VipPlanOption("1_year", "1 Year VIP", 12, 210.0, 30)
    )
) {
    val needsUsernameSetup: Boolean
        get() = isAuthenticated && profile != null && !profile.usernameChosen
}

class UserViewModel(
    private val authRepo: AuthRepository,
    private val lotteryRepo: UserLotteryRepository
) : ViewModel() {

    private val _state = MutableStateFlow(UserUiState())
    val state: StateFlow<UserUiState> = _state.asStateFlow()

    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val messages = _messages.asSharedFlow()

    private var usernameCheckJob: Job? = null

    init {
        viewModelScope.launch {
            authRepo.restoreSession()
            syncServerTime()
            refreshAll()
            _state.update { it.copy(authLoading = false) }
        }
        viewModelScope.launch {
            while (true) {
                delay(1000L)
                val now = System.currentTimeMillis() + _state.value.serverTimeOffsetMs
                val cd = _state.value.otpCooldownSeconds
                val rcd = _state.value.recoveryCooldownSeconds
                _state.update {
                    it.copy(
                        currentTimeMs = now,
                        otpCooldownSeconds = if (cd > 0) cd - 1 else 0,
                        recoveryCooldownSeconds = if (rcd > 0) rcd - 1 else 0
                    )
                }
            }
        }
    }

    private fun toast(msg: String) {
        _messages.tryEmit(msg)
    }

    fun toggleSound() {
        _state.update { it.copy(soundEnabled = !it.soundEnabled) }
        toast(if (_state.value.soundEnabled) "Sound FX Enabled" else "Sound FX Muted")
    }

    private suspend fun syncServerTime() {
        val srv = lotteryRepo.getServerTimeMs()
        _state.update { it.copy(serverTimeOffsetMs = srv - System.currentTimeMillis()) }
    }

    fun refreshAll() {
        viewModelScope.launch {
            val uid = authRepo.currentUserId()
            val eventsRes = lotteryRepo.fetchPublicEvents().getOrDefault(emptyList())
            val leaderboard = lotteryRepo.fetchLeaderboard()

            if (uid == null) {
                _state.update {
                    it.copy(
                        isAuthenticated = false,
                        profile = null,
                        wallet = LotteryWallet(),
                        events = eventsRes,
                        leaderboard = leaderboard,
                        tickets = emptyList(),
                        ledger = emptyList(),
                        deposits = emptyList(),
                        withdrawals = emptyList(),
                        notifications = emptyList(),
                        supportTickets = emptyList(),
                        referrals = emptyList(),
                        referralRewards = emptyList()
                    )
                }
                return@launch
            }

            val profile = authRepo.fetchCurrentProfile().getOrNull()
            val wallet = lotteryRepo.fetchWallet().getOrNull() ?: LotteryWallet(
                address = profile?.trc20Address.orEmpty()
            )
            val walletAddr = wallet.address.ifBlank { profile?.trc20Address.orEmpty() }
            val tickets = lotteryRepo.fetchUserTickets().getOrDefault(emptyList())
            val ledger = lotteryRepo.fetchWalletLedger().getOrDefault(emptyList())
            val deposits = lotteryRepo.fetchDeposits().getOrDefault(emptyList())
            val withdrawals = lotteryRepo.fetchWithdrawals().getOrDefault(emptyList())
            val notifications = lotteryRepo.fetchNotifications(walletAddr)
            val supportTickets = lotteryRepo.fetchSupportTickets()
            val referrals = lotteryRepo.fetchReferrals()
            val referralRewards = lotteryRepo.fetchReferralRewards()
            val daily = lotteryRepo.getDailyRewardStatus(walletAddr)

            _state.update {
                it.copy(
                    isAuthenticated = true,
                    profile = profile,
                    wallet = wallet,
                    events = eventsRes,
                    tickets = tickets,
                    ledger = ledger,
                    deposits = deposits,
                    withdrawals = withdrawals,
                    notifications = notifications,
                    supportTickets = supportTickets,
                    leaderboard = leaderboard,
                    referrals = referrals,
                    referralRewards = referralRewards,
                    dailyReward = daily
                )
            }
        }
    }

    fun clearAuthError() {
        _state.update { it.copy(authError = null) }
    }

    fun resetUsernameCheck() {
        usernameCheckJob?.cancel()
        _state.update { it.copy(usernameStatus = "idle", usernameMsg = "") }
    }

    fun checkUsernameLive(raw: String, currentUsername: String? = null) {
        usernameCheckJob?.cancel()
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) {
            _state.update { it.copy(usernameStatus = "idle", usernameMsg = "") }
            return
        }
        val clean = trimmed.replace(Regex("^@\\s*"), "").trim()
        if (clean.isEmpty() || !Regex("^[a-zA-Z0-9_]+$").matches(clean)) {
            _state.update {
                it.copy(
                    usernameStatus = "invalid",
                    usernameMsg = "Only letters (a-z, A-Z), numbers (0-9), and underscore (_) are allowed"
                )
            }
            return
        }
        if (clean.length < 3) {
            _state.update {
                it.copy(usernameStatus = "invalid", usernameMsg = "User ID must be at least 3 characters")
            }
            return
        }
        if (clean.length > 20) {
            _state.update {
                it.copy(usernameStatus = "invalid", usernameMsg = "User ID cannot exceed 20 characters")
            }
            return
        }
        if (!currentUsername.isNullOrBlank() && clean.equals(currentUsername, ignoreCase = true)) {
            _state.update { it.copy(usernameStatus = "invalid", usernameMsg = "Current User ID") }
            return
        }

        _state.update { it.copy(usernameStatus = "checking", usernameMsg = "Checking availability...") }
        usernameCheckJob = viewModelScope.launch {
            delay(350L)
            val res = authRepo.checkUsernameAvailability(clean)
            _state.update {
                it.copy(
                    usernameStatus = if (res.valid) "valid" else "invalid",
                    usernameMsg = if (res.valid) "✓ User ID is available!" else res.message
                )
            }
        }
    }

    fun signInWithGoogle() {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.signInWithGoogle()
            _state.update { it.copy(isBusy = false) }
            if (res.isFailure) {
                _state.update {
                    it.copy(authError = res.exceptionOrNull()?.message ?: "Google sign-in could not launch.")
                }
            }
        }
    }

    fun onOAuthSessionRestored() {
        viewModelScope.launch {
            refreshAll()
            toast("Signed in with Google! Welcome to EarnFlow.")
        }
    }

    fun signIn(email: String, password: String) {
        viewModelScope.launch {
            val trimmed = email.trim()
            if (trimmed.isEmpty() || password.isEmpty()) {
                _state.update { it.copy(authError = "Please enter both email and password.") }
                return@launch
            }
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.signInWithEmail(trimmed, password)
            if (res.isSuccess) {
                refreshAll()
                toast("Welcome back! Successfully logged in.")
            } else {
                _state.update {
                    it.copy(authError = res.exceptionOrNull()?.message ?: "Invalid email or password.")
                }
            }
            _state.update { it.copy(isBusy = false) }
        }
    }

    fun requestSignup(email: String, username: String, password: String) {
        viewModelScope.launch {
            val cleanUsername = username.trim().replace(Regex("^@\\s*"), "")
            val (emailValid, emailOrErr) = authRepo.validateOtpEmail(email)
            if (!emailValid) {
                _state.update { it.copy(authError = emailOrErr) }
                return@launch
            }
            if (_state.value.usernameStatus != "valid") {
                val availability = authRepo.checkUsernameAvailability(cleanUsername)
                if (!availability.valid) {
                    _state.update { it.copy(authError = availability.message) }
                    return@launch
                }
            }
            if (password.length < 8) {
                _state.update { it.copy(authError = "Password must be at least 8 characters long.") }
                return@launch
            }
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.requestSignupOtp(emailOrErr, password, cleanUsername)
            if (res.success) {
                val nextCd = if (res.retryAfterSeconds > 0) res.retryAfterSeconds else res.cooldownSeconds.coerceAtLeast(60)
                _state.update {
                    it.copy(
                        isBusy = false,
                        signupStep = 2,
                        signupPendingEmail = emailOrErr,
                        signupPendingUsername = cleanUsername,
                        otpCooldownSeconds = nextCd
                    )
                }
                toast("Verification code sent to $emailOrErr. Check inbox or spam.")
            } else {
                _state.update {
                    it.copy(
                        isBusy = false,
                        authError = res.error ?: "Unable to initialize account.",
                        otpCooldownSeconds = if (res.retryAfterSeconds > 0) res.retryAfterSeconds else 0
                    )
                }
            }
        }
    }

    fun verifySignupOtp(otpCode: String) {
        viewModelScope.launch {
            val token = otpCode.trim()
            if (token.length < 6) {
                _state.update { it.copy(authError = "Please enter the full 6-digit verification code.") }
                return@launch
            }
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.verifySignupOtp(
                email = _state.value.signupPendingEmail,
                token = token,
                username = _state.value.signupPendingUsername
            )
            if (res.isSuccess) {
                _state.update { it.copy(signupStep = 1, isBusy = false) }
                refreshAll()
                toast("Account successfully created & verified! Welcome to EarnFlow.")
            } else {
                _state.update {
                    it.copy(
                        isBusy = false,
                        authError = res.exceptionOrNull()?.message ?: "Invalid or expired OTP code."
                    )
                }
            }
        }
    }

    fun resendSignupOtp() {
        viewModelScope.launch {
            if (_state.value.otpCooldownSeconds > 0) return@launch
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.resendSignupOtp(_state.value.signupPendingEmail)
            if (res.success) {
                val nextCd = if (res.retryAfterSeconds > 0) res.retryAfterSeconds else res.cooldownSeconds.coerceAtLeast(60)
                _state.update { it.copy(isBusy = false, otpCooldownSeconds = nextCd) }
                toast("New verification code sent.")
            } else {
                _state.update {
                    it.copy(
                        isBusy = false,
                        authError = res.error ?: "Unable to resend OTP.",
                        otpCooldownSeconds = res.retryAfterSeconds
                    )
                }
            }
        }
    }

    fun resetSignupFlow() {
        _state.update { it.copy(signupStep = 1, authError = null) }
    }

    fun resetRecoveryFlow() {
        _state.update { it.copy(recoveryStep = 1, authError = null) }
    }

    fun requestPasswordReset(email: String) {
        viewModelScope.launch {
            val (emailValid, emailOrErr) = authRepo.validateOtpEmail(email)
            if (!emailValid) {
                _state.update { it.copy(authError = emailOrErr) }
                return@launch
            }
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.requestPasswordResetOtp(emailOrErr)
            if (res.success) {
                val nextCd = if (res.retryAfterSeconds > 0) res.retryAfterSeconds else res.cooldownSeconds.coerceAtLeast(60)
                _state.update {
                    it.copy(
                        isBusy = false,
                        recoveryStep = 2,
                        recoveryPendingEmail = emailOrErr,
                        recoveryCooldownSeconds = nextCd
                    )
                }
                toast("Password reset OTP sent to $emailOrErr.")
            } else {
                _state.update {
                    it.copy(
                        isBusy = false,
                        authError = res.error ?: "Unable to send reset code.",
                        recoveryCooldownSeconds = res.retryAfterSeconds
                    )
                }
            }
        }
    }

    fun completePasswordReset(otpCode: String, newPassword: String, confirmPassword: String, onDone: () -> Unit) {
        viewModelScope.launch {
            val cleanToken = otpCode.trim()
            if (cleanToken.length < 6) {
                _state.update { it.copy(authError = "Please enter the full 6-digit verification code.") }
                return@launch
            }
            if (newPassword.length < 8) {
                _state.update { it.copy(authError = "New password must be at least 8 characters long.") }
                return@launch
            }
            if (newPassword != confirmPassword) {
                _state.update { it.copy(authError = "Passwords do not match. Please re-enter.") }
                return@launch
            }
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.verifyRecoveryOtpAndResetPassword(
                email = _state.value.recoveryPendingEmail,
                token = cleanToken,
                newPassword = newPassword
            )
            if (res.isSuccess) {
                _state.update { it.copy(isBusy = false, recoveryStep = 1) }
                refreshAll()
                toast("Password successfully reset! Welcome back.")
                onDone()
            } else {
                _state.update {
                    it.copy(
                        isBusy = false,
                        authError = res.exceptionOrNull()?.message ?: "Invalid or expired OTP code."
                    )
                }
            }
        }
    }

    fun savePermanentUsername(newUsername: String) {
        viewModelScope.launch {
            val clean = newUsername.trim().replace(Regex("^@\\s*"), "")
            _state.update { it.copy(isBusy = true) }
            val avail = authRepo.checkUsernameAvailability(clean)
            if (!avail.valid) {
                _state.update { it.copy(isBusy = false) }
                toast(avail.message)
                return@launch
            }
            val res = authRepo.updateUsername(clean)
            _state.update { it.copy(isBusy = false) }
            if (res.isSuccess) {
                refreshAll()
                toast("Player User ID @$clean saved!")
            } else {
                toast(res.exceptionOrNull()?.message ?: "Failed to update User ID.")
            }
        }
    }

    fun signOut() {
        viewModelScope.launch {
            authRepo.signOut()
            refreshAll()
            toast("Signed out cleanly.")
        }
    }

    fun loadTakenTickets(eventId: String) {
        viewModelScope.launch {
            val taken = lotteryRepo.fetchTakenTicketNumbers(eventId).toSet()
            _state.update { it.copy(takenTicketsForSelected = taken) }
        }
    }

    fun buyTicketsBatch(event: LotteryEvent, digitsList: List<String>, onComplete: () -> Unit) {
        viewModelScope.launch {
            val cleanList = digitsList.map { it.filter(Char::isDigit).padStart(4, '0').takeLast(4) }.distinct()
            if (cleanList.isEmpty()) return@launch
            _state.update { it.copy(isBusy = true) }
            val walletAddr = _state.value.wallet.address.ifBlank { _state.value.profile?.trc20Address.orEmpty() }
            val username = _state.value.profile?.username ?: _state.value.profile?.email ?: "Player"
            val res = lotteryRepo.buyTickets(event.id, cleanList, walletAddr, username)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) {
                refreshAll()
                onComplete()
            } else {
                loadTakenTickets(event.id)
            }
        }
    }

    fun createDeposit(amount: Double) {
        viewModelScope.launch {
            if (amount < 20.0 || amount > 500.0) {
                toast("Deposit amount must be between 20 USDT and 500 USDT.")
                return@launch
            }
            _state.update { it.copy(isBusy = true) }
            val res = lotteryRepo.createDepositInvoice(amount)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAll()
        }
    }

    fun requestWithdrawal(amount: Double, destinationAddress: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val walletAddr = _state.value.wallet.address.ifBlank { destinationAddress }
            val res = lotteryRepo.requestWithdrawal(amount, destinationAddress, walletAddr)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAll()
        }
    }

    fun claimDailyBonus() {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val addr = _state.value.wallet.address.ifBlank { _state.value.profile?.trc20Address.orEmpty() }
            val res = lotteryRepo.claimDailyBonus(addr)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            refreshAll()
        }
    }

    fun spinWheel() {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val addr = _state.value.wallet.address.ifBlank { _state.value.profile?.trc20Address.orEmpty() }
            val res = lotteryRepo.spinLuckyWheel(addr)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            refreshAll()
        }
    }

    fun buyVip(planId: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val addr = _state.value.wallet.address.ifBlank { _state.value.profile?.trc20Address.orEmpty() }
            val res = lotteryRepo.purchaseVipMembership(planId, addr)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAll()
        }
    }

    fun saveTrc20(address: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = authRepo.updateTrc20Address(address)
            _state.update { it.copy(isBusy = false) }
            if (res.isSuccess) {
                refreshAll()
                toast("TRC-20 Wallet Address saved successfully!")
            } else {
                toast(res.exceptionOrNull()?.message ?: "Failed to save address.")
            }
        }
    }

    fun submitSupport(subject: String, message: String) {
        viewModelScope.launch {
            val profile = _state.value.profile ?: return@launch
            _state.update { it.copy(isBusy = true) }
            val res = lotteryRepo.submitSupportTicket(
                name = profile.username ?: "Player",
                username = profile.username ?: "Player",
                email = profile.email.orEmpty(),
                subject = subject,
                message = message,
                walletAddress = _state.value.wallet.address
            )
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAll()
        }
    }

    fun markNotificationRead(id: String) {
        viewModelScope.launch {
            lotteryRepo.markNotificationRead(id, _state.value.wallet.address)
            refreshAll()
        }
    }

    fun markAllNotificationsRead() {
        viewModelScope.launch {
            lotteryRepo.markAllNotificationsRead(_state.value.wallet.address)
            refreshAll()
            toast("All notifications marked as read.")
        }
    }
}
