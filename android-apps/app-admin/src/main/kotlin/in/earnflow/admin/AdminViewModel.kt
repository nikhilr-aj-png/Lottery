package `in`.earnflow.admin

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import `in`.earnflow.core.admin.AdminRepository
import `in`.earnflow.core.model.AdminBroadcast
import `in`.earnflow.core.model.AdminUserSummary
import `in`.earnflow.core.model.LotteryEvent
import `in`.earnflow.core.model.PlatformSettingRow
import `in`.earnflow.core.model.ReferralEntry
import `in`.earnflow.core.model.SupportTicket
import `in`.earnflow.core.model.UserProfile
import `in`.earnflow.core.model.WinnerPayout
import `in`.earnflow.core.model.WithdrawalRequest
import `in`.earnflow.core.supabase.AuthRepository
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonPrimitive

data class AdminUiState(
    val authLoading: Boolean = true,
    val isAuthenticated: Boolean = false,
    val isAuthorizedAdmin: Boolean = false,
    val isSuperAdmin: Boolean = false,
    val profile: UserProfile? = null,
    val authError: String? = null,
    val isBusy: Boolean = false,
    val currentTimeMs: Long = System.currentTimeMillis(),
    val events: List<LotteryEvent> = emptyList(),
    val withdrawals: List<WithdrawalRequest> = emptyList(),
    val winnerPayouts: List<WinnerPayout> = emptyList(),
    val users: List<AdminUserSummary> = emptyList(),
    val supportTickets: List<SupportTicket> = emptyList(),
    val broadcasts: List<AdminBroadcast> = emptyList(),
    val referrals: List<ReferralEntry> = emptyList(),
    val platformSettingsRows: List<PlatformSettingRow> = emptyList(),
    val houseFeePercent: Double = 5.0,
    val minWithdrawal: Double = 5.0,
    val maxWithdrawal: Double = 10000.0,
    val vipPrice1Month: Double = 25.0,
    val resultsRetentionHours: Double = 1.0
)

class AdminViewModel(
    private val authRepo: AuthRepository,
    private val adminRepo: AdminRepository
) : ViewModel() {

    private val _state = MutableStateFlow(AdminUiState())
    val state: StateFlow<AdminUiState> = _state.asStateFlow()

    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val messages = _messages.asSharedFlow()

    init {
        viewModelScope.launch {
            authRepo.restoreSession()
            verifyAndLoad()
            _state.update { it.copy(authLoading = false) }
        }
        viewModelScope.launch {
            while (true) {
                delay(1000L)
                _state.update { it.copy(currentTimeMs = System.currentTimeMillis()) }
            }
        }
    }

    private fun toast(msg: String) {
        _messages.tryEmit(msg)
    }

    private suspend fun verifyAndLoad() {
        val uid = authRepo.currentUserId()
        if (uid == null) {
            _state.update {
                it.copy(
                    isAuthenticated = false,
                    isAuthorizedAdmin = false,
                    isSuperAdmin = false,
                    profile = null,
                    events = emptyList(),
                    withdrawals = emptyList(),
                    winnerPayouts = emptyList(),
                    users = emptyList(),
                    supportTickets = emptyList(),
                    broadcasts = emptyList()
                )
            }
            return
        }

        val verified = authRepo.verifyServerAdminAccess()
        if (!verified.isAdmin) {
            _state.update {
                it.copy(
                    isAuthenticated = true,
                    isAuthorizedAdmin = false,
                    isSuperAdmin = false,
                    profile = verified.profile
                )
            }
            return
        }

        _state.update {
            it.copy(
                isAuthenticated = true,
                isAuthorizedAdmin = true,
                isSuperAdmin = verified.isSuperAdmin,
                profile = verified.profile
            )
        }
        refreshAdminData()
    }

    fun signInAdmin(email: String, password: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true, authError = null) }
            val res = authRepo.signInWithEmail(email, password)
            if (res.isFailure) {
                _state.update {
                    it.copy(
                        isBusy = false,
                        authError = res.exceptionOrNull()?.message ?: "Invalid credentials."
                    )
                }
                return@launch
            }

            val verified = authRepo.verifyServerAdminAccess()
            if (!verified.isAdmin) {
                authRepo.signOut()
                _state.update {
                    it.copy(
                        isBusy = false,
                        isAuthenticated = false,
                        isAuthorizedAdmin = false,
                        isSuperAdmin = false,
                        authError = "Access Denied: Server verification confirmed this account does not hold Admin or Super Admin authorization."
                    )
                }
                return@launch
            }

            _state.update {
                it.copy(
                    isBusy = false,
                    isAuthenticated = true,
                    isAuthorizedAdmin = true,
                    isSuperAdmin = verified.isSuperAdmin,
                    profile = verified.profile
                )
            }
            refreshAdminData()
            toast("Welcome to EarnFlow Admin Console.")
        }
    }

    fun signOut() {
        viewModelScope.launch {
            authRepo.signOut()
            verifyAndLoad()
            toast("Admin session locked & signed out.")
        }
    }

    fun refreshAdminData() {
        viewModelScope.launch {
            if (!_state.value.isAuthorizedAdmin) return@launch
            val events = adminRepo.fetchAllEventsAdmin().getOrDefault(emptyList())
            val withdrawals = adminRepo.fetchAllWithdrawals().getOrDefault(emptyList())
            val payouts = adminRepo.fetchWinnerPayouts().getOrDefault(emptyList())
            val users = adminRepo.fetchAllUsers().getOrDefault(emptyList())
            val tickets = adminRepo.fetchAllSupportTickets().getOrDefault(emptyList())
            val broadcasts = adminRepo.fetchBroadcasts().getOrDefault(emptyList())
            val referrals = adminRepo.fetchAllReferralsAdmin()
            val settingsRows = adminRepo.fetchPlatformSettingsRows()

            val globalObj = settingsRows.firstOrNull { it.key == "global" }?.value as? JsonObject
            val houseFee = globalObj?.get("houseFeePercent")?.jsonPrimitive?.doubleOrNull ?: _state.value.houseFeePercent
            val minWd = globalObj?.get("minWithdrawal")?.jsonPrimitive?.doubleOrNull ?: _state.value.minWithdrawal
            val maxWd = globalObj?.get("maxWithdrawal")?.jsonPrimitive?.doubleOrNull ?: _state.value.maxWithdrawal
            val vipPrice = globalObj?.get("vipMembershipPrice")?.jsonPrimitive?.doubleOrNull ?: _state.value.vipPrice1Month
            val retention = globalObj?.get("resultsRetentionHours")?.jsonPrimitive?.doubleOrNull ?: _state.value.resultsRetentionHours

            _state.update {
                it.copy(
                    events = events,
                    withdrawals = withdrawals,
                    winnerPayouts = payouts,
                    users = users,
                    supportTickets = tickets,
                    broadcasts = broadcasts,
                    referrals = referrals,
                    platformSettingsRows = settingsRows,
                    houseFeePercent = houseFee,
                    minWithdrawal = minWd,
                    maxWithdrawal = maxWd,
                    vipPrice1Month = vipPrice,
                    resultsRetentionHours = retention
                )
            }
        }
    }

    fun createEvent(
        title: String,
        ticketPrice: Double,
        poolPrize: Double,
        durationMinutes: Int,
        category: String,
        drawMode: String,
        winnerCount: Int,
        presetDigits: String?
    ) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.createLotteryEvent(
                title = title,
                ticketPrice = ticketPrice,
                poolPrize = poolPrize,
                durationMinutes = durationMinutes,
                category = category,
                drawMode = drawMode,
                winnerCount = winnerCount,
                presetDigits = presetDigits
            )
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun saveWinningDigits(eventId: String, digits: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.saveWinningDigits(eventId, listOf(digits))
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun togglePauseEvent(event: LotteryEvent) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.setEventPaused(event.id, !event.isPaused)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun executeDraw(event: LotteryEvent, customDigits: String?) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.executeDraw(event.id, customDigits, event.winnerCount)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun deleteEvent(eventId: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.deleteOrArchiveEvent(eventId)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun approveWithdrawal(orderId: String, txHash: String?) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.processWithdrawal(orderId, "approve", txHash)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun rejectWithdrawal(orderId: String, notes: String?) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.processWithdrawal(orderId, "reject", null, notes)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun adjustUserWallet(userId: String, action: String, amount: Double, reason: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.adjustUserWallet(userId, action, amount, reason)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun updateUserCategory(userId: String, nextCategory: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.updateUserCategory(userId, nextCategory, "Admin app toggle")
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun toggleUserStatus(userId: String, currentStatus: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.toggleUserStatus(userId, currentStatus)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun updateUserRole(userId: String, nextRole: String) {
        viewModelScope.launch {
            if (!_state.value.isSuperAdmin) {
                toast("Only Super Admins can change account roles.")
                return@launch
            }
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.updateUserRole(userId, nextRole)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun replySupportTicket(ticketId: String, status: String, reply: String?) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.replySupportTicket(ticketId, status, reply)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun sendBroadcast(title: String, message: String, type: String) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.saveAndSendBroadcast(title, message, type)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }

    fun savePlatformSettings(
        houseFee: Double,
        minWithdrawal: Double,
        maxWithdrawal: Double,
        vipPrice: Double,
        retentionHours: Double
    ) {
        viewModelScope.launch {
            _state.update { it.copy(isBusy = true) }
            val res = adminRepo.updatePlatformSettings(houseFee, minWithdrawal, maxWithdrawal, vipPrice, retentionHours)
            _state.update { it.copy(isBusy = false) }
            toast(res.message)
            if (res.success) refreshAdminData()
        }
    }
}
