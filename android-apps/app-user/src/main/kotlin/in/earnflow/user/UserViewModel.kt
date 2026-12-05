package `in`.earnflow.user

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import `in`.earnflow.core.model.DailyRewardStatus
import `in`.earnflow.core.model.DepositOrder
import `in`.earnflow.core.model.LeaderboardEntry
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.model.LotteryTicket
import `in`.earnflow.core.model.LotteryWallet
import `in`.earnflow.core.model.SupportTicket
import `in`.earnflow.core.model.UserNotification
import `in`.earnflow.core.model.UserProfile
import `in`.earnflow.core.model.VipPlanOption
import `in`.earnflow.core.model.WalletLedgerEntry
import `in`.earnflow.core.model.WithdrawalRequest
import `in`.earnflow.core.supabase.AuthRepository
import `in`.earnflow.core.supabase.UserLotteryRepository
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
    val vipPlans: List<VipPlanOption> = listOf(
        VipPlanOption("1_month", "1 Month VIP", 1, 25.0, 0),
        VipPlanOption("3_months", "3 Months VIP", 3, 67.5, 10),
        VipPlanOption("6_months", "6 Months VIP", 6, 120.0, 20),
        VipPlanOption("1_year", "1 Year VIP", 12, 210.0, 30)
    )
)

class UserViewModel(
    private val authRepo: AuthRepository,
    private val lotteryRepo: UserLotteryRepository
) : ViewModel() {

    private val _state = MutableStateFlow(UserUiState())
    val state: StateFlow<UserUiState> = _state.asStateFlow()

    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val messages = _messages.asSharedFlow()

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
                _state.update {
                    it.copy(
                        currentTimeMs = now,
                        otpCooldownSeconds = if (cd > 0) cd - 1 else 0
                    )
                }
            }
        }
    }

    private fun toast(msg: String) {
        _messages.tryEmit(msg)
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
                        supportTickets = emptyList()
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
                    dailyReward = daily
                )
            }
        }
    }

    fun clearAuthError() {
        _state.update { it.copy(authError = null) }
    }

    fun signIn(email: String, password: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.signInWithEmail(email, password)
            if (res.isSuccess) {
                refreshAll()
                toast("Welcome back to EarnFlow!")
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
            if (password.length < 8) {
                _state.update { it.copy(authError = "Password must be at least 8 characters long.") }
                return@launch
            }
            _state.update { it.copy(isBusy = true, authError = null) }
            val availability = authRepo.checkUsernameAvailability(cleanUsername)
            if (!availability.valid) {
                _state.update { it.copy(isBusy = false, authError = availability.message) }
                return@launch
            }
            val res = authRepo.requestSignupOtp(email, password, cleanUsername)
            if (res.success) {
                _state.update {
                    it.copy(
                        isBusy = false,
                        signupStep = 2,
                        signupPendingEmail = email.trim().lowercase(),
                        signupPendingUsername = cleanUsername,
                        otpCooldownSeconds = res.cooldownSeconds.coerceAtLeast(0)
                    )
                }
                toast("Verification code sent to ${email.trim().lowercase()}.")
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
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.verifySignupOtp(
                email = _state.value.signupPendingEmail,
                token = otpCode,
                username = _state.value.signupPendingUsername
            )
            if (res.isSuccess) {
                _state.update { it.copy(signupStep = 1, isBusy = false) }
                refreshAll()
                toast("Account created & verified!")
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
                _state.update { it.copy(isBusy = false, otpCooldownSeconds = res.cooldownSeconds) }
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

    fun requestPasswordReset(email: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.requestPasswordResetOtp(email)
            if (res.success) {
                _state.update {
                    it.copy(
                        isBusy = false,
                        recoveryStep = 2,
                        recoveryPendingEmail = email.trim().lowercase(),
                        otpCooldownSeconds = res.cooldownSeconds
                    )
                }
                toast("Password reset OTP sent.")
            } else {
                _state.update {
                    it.copy(
                        isBusy = false,
                        authError = res.error ?: "Unable to send reset code.",
                        otpCooldownSeconds = res.retryAfterSeconds
                    )
                }
            }
        }
    }

    fun completePasswordReset(otpCode: String, newPassword: String, onDone: () -> Unit) {
        viewModelScope.launch {
            if (newPassword.length < 8) {
                _state.update { it.copy(authError = "New password must be at least 8 characters long.") }
                return@launch
            }
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.verifyRecoveryOtpAndResetPassword(
                email = _state.value.recoveryPendingEmail,
                token = otpCode,
                newPassword = newPassword
            )
            if (res.isSuccess) {
                _state.update { it.copy(isBusy = false, recoveryStep = 1) }
                refreshAll()
                toast("Password updated! Signed in.")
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

    fun signOut() {
        viewModelScope.launch {
            authRepo.signOut()
            refreshAll()
            toast("Signed out.")
        }
    }

    fun loadTakenTickets(eventId: String) {
        viewModelScope.launch {
            val taken = lotteryRepo.fetchTakenTicketNumbers(eventId).toSet()
            _state.update { it.copy(takenTicketsForSelected = taken) }
        }
    }

    fun buyTicket(event: LotteryEvent, digits: String, onComplete: () -> Unit) {
        viewModelScope.launch {
            val clean = digits.filter(Char::isDigit).padStart(4, '0').takeLast(4)
            _state.update { it.copy(isBusy = true) }
            val walletAddr = _state.value.wallet.address.ifBlank { _state.value.profile?.trc20Address.orEmpty() }
            val username = _state.value.profile?.username ?: _state.value.profile?.email ?: "Player"
            val res = lotteryRepo.buyTickets(event.id, listOf(clean), walletAddr, username)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) {
                refreshAll()
                onComplete()
            }
        }
    }

    fun createDeposit(amount: Double) {
        viewModelScope.launch {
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
                toast("TRC-20 address saved!")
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
}
