import React, { useState, useEffect, useRef, useCallback } from 'react';
import { useLottery } from '../context/LotteryContext';
import {
  OTP_COOLDOWN_SECONDS,
  clearOtpCooldown,
  getRemainingOtpCooldown,
  normalizeAuthEmail,
  setOtpCooldown,
  validateOtpRecipientEmail,
  validateSignupPassword,
} from '../utils/authEmailGuard';
import { 
  X, 
  Mail, 
  Lock, 
  LogIn, 
  AlertCircle,
  AtSign,
  CheckCircle2,
  Loader2,
  KeyRound,
  RotateCcw,
  ArrowRight,
  Eye,
  EyeOff
} from 'lucide-react';

export default function AuthModal() {
  const ctx = useLottery();
  if (!ctx.isAuthModalOpen) return null;
  return <AuthModalContent />;
}

function AuthModalContent() {
  const {
    user,
    setIsAuthModalOpen,
    authMode,
    setAuthMode,
    loginWithEmail,
    signupWithEmail,
    checkUsernameAvailability,
    verifyEmailOtp,
    resendSignupOtp,
    loginWithGoogle,
    requestPasswordReset,
    verifyPasswordResetOtp,
    showToast
  } = useLottery();

  // Shared non-credential modal UI state
  const [loading, setLoading] = useState(false);
  const [errorMsg, setErrorMsg] = useState('');
  const debounceTimer = useRef<any>(null);
  const otpInFlightRef = useRef(false);

  // 1. Isolated Sign-In (Login) state
  const [loginEmail, setLoginEmail] = useState('');
  const [loginPassword, setLoginPassword] = useState('');
  const [showLoginPassword, setShowLoginPassword] = useState(false);

  // 2. Isolated Create Account (Signup) & Signup OTP state
  const [signupUsername, setSignupUsername] = useState('');
  const [signupEmail, setSignupEmail] = useState('');
  const [signupPassword, setSignupPassword] = useState('');
  const [showSignupPassword, setShowSignupPassword] = useState(false);
  const [signupHoneypot, setSignupHoneypot] = useState('');
  const [usernameStatus, setUsernameStatus] = useState<'idle' | 'checking' | 'valid' | 'invalid'>('idle');
  const [usernameMsg, setUsernameMsg] = useState('');
  const [signupStep, setSignupStep] = useState<1 | 2>(1);
  const [signupOtpCode, setSignupOtpCode] = useState('');
  const [countdown, setCountdown] = useState(() => getRemainingOtpCooldown('signup', ''));
  const canResend = countdown <= 0;

  // 3. Isolated Forgot Password / Recovery state
  const [forgotEmail, setForgotEmail] = useState('');
  const [forgotStep, setForgotStep] = useState<1 | 2>(1);
  const [forgotOtpCode, setForgotOtpCode] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [showNewPassword, setShowNewPassword] = useState(false);
  const [forgotCountdown, setForgotCountdown] = useState(() => getRemainingOtpCooldown('recovery', ''));
  const forgotCanResend = forgotCountdown <= 0;

  const resetLoginForm = useCallback(() => {
    setLoginEmail('');
    setLoginPassword('');
    setShowLoginPassword(false);
  }, []);

  const resetSignupForm = useCallback(() => {
    if (debounceTimer.current) {
      clearTimeout(debounceTimer.current);
      debounceTimer.current = null;
    }
    setSignupUsername('');
    setSignupEmail('');
    setSignupPassword('');
    setShowSignupPassword(false);
    setSignupHoneypot('');
    setUsernameStatus('idle');
    setUsernameMsg('');
    setSignupStep(1);
    setSignupOtpCode('');
  }, []);

  const resetRecoveryForm = useCallback(() => {
    setForgotEmail('');
    setForgotStep(1);
    setForgotOtpCode('');
    setNewPassword('');
    setConfirmPassword('');
    setShowNewPassword(false);
  }, []);

  const resetAllAuthForms = useCallback(() => {
    resetLoginForm();
    resetSignupForm();
    resetRecoveryForm();
    setErrorMsg('');
    setLoading(false);
    otpInFlightRef.current = false;
  }, [resetLoginForm, resetSignupForm, resetRecoveryForm]);

  const handleCloseModal = useCallback(() => {
    resetAllAuthForms();
    setIsAuthModalOpen(false);
  }, [resetAllAuthForms, setIsAuthModalOpen]);

  const switchAuthMode = useCallback((nextMode: 'login' | 'signup' | 'forgot') => {
    resetAllAuthForms();
    setAuthMode(nextMode);
  }, [resetAllAuthForms, setAuthMode]);

  // Close & wipe temporary auth state on Escape key
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.preventDefault();
        handleCloseModal();
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [handleCloseModal]);

  // Auto-close AuthModal whenever authentication completes (e.g. Google OAuth deep link or Email/OTP sign-in)
  useEffect(() => {
    if (user) {
      handleCloseModal();
    }
  }, [user, handleCloseModal]);

  // Reset pending external OAuth spinner if user returns cleanly from Chrome Custom Tab without signing in
  useEffect(() => {
    let resumeTimer: ReturnType<typeof setTimeout> | null = null;
    const handleAppResume = () => {
      if (resumeTimer) clearTimeout(resumeTimer);
      resumeTimer = setTimeout(() => {
        setLoading(false);
      }, 1200);
    };
    const handleOAuthError = (ev: Event) => {
      if (resumeTimer) clearTimeout(resumeTimer);
      const custom = ev as CustomEvent<{ message?: string }>;
      setLoading(false);
      if (custom?.detail?.message) {
        setErrorMsg(custom.detail.message);
      }
    };
    window.addEventListener('earnflow:app-resume', handleAppResume);
    window.addEventListener('earnflow:oauth-error', handleOAuthError);
    return () => {
      if (resumeTimer) clearTimeout(resumeTimer);
      window.removeEventListener('earnflow:app-resume', handleAppResume);
      window.removeEventListener('earnflow:oauth-error', handleOAuthError);
    };
  }, []);

  // Resend OTP countdown timer for signup
  useEffect(() => {
    if (signupStep !== 2 || countdown <= 0) return;
    const timer = setInterval(() => setCountdown((prev) => Math.max(0, prev - 1)), 1000);
    return () => clearInterval(timer);
  }, [signupStep, countdown]);

  // Resend OTP countdown timer for forgot password
  useEffect(() => {
    if (authMode !== 'forgot' || forgotStep !== 2 || forgotCountdown <= 0) return;
    const timer = setInterval(() => setForgotCountdown((prev) => Math.max(0, prev - 1)), 1000);
    return () => clearInterval(timer);
  }, [authMode, forgotStep, forgotCountdown]);

  // Live validation for Username (Alphabet, number, _, @ only)
  const handleUsernameChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const val = e.target.value;
    setSignupUsername(val);
    setErrorMsg('');

    if (debounceTimer.current) clearTimeout(debounceTimer.current);

    if (!val.trim()) {
      setUsernameStatus('idle');
      setUsernameMsg('');
      return;
    }

    const strippedVal = val.trim().replace(/^@\s*/, '').trim();
    const validCharsRegex = /^[a-zA-Z0-9_]+$/;
    if (!strippedVal || !validCharsRegex.test(strippedVal)) {
      setUsernameStatus('invalid');
      setUsernameMsg('Only letters (a-z, A-Z), numbers (0-9), and underscore (_) are allowed');
      return;
    }

    if (strippedVal.length < 3) {
      setUsernameStatus('invalid');
      setUsernameMsg('User ID must be at least 3 characters');
      return;
    }

    if (strippedVal.length > 20) {
      setUsernameStatus('invalid');
      setUsernameMsg('User ID cannot exceed 20 characters');
      return;
    }

    setUsernameStatus('checking');
    setUsernameMsg('Checking availability...');

    debounceTimer.current = setTimeout(async () => {
      const res = await checkUsernameAvailability(val);
      if (res.valid) {
        setUsernameStatus('valid');
        setUsernameMsg('✓ User ID is available!');
      } else {
        setUsernameStatus('invalid');
        setUsernameMsg(res.message || 'User ID is already taken');
      }
    }, 350);
  };

  // Handle Login submission: keep loginEmail on failure, clear loginPassword immediately
  const handleLoginSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (loading) return;
    setErrorMsg('');

    const trimmedEmail = loginEmail.trim();
    if (!trimmedEmail || !loginPassword) {
      setErrorMsg('Please enter both email and password.');
      return;
    }
    if (!trimmedEmail.includes('@') || !trimmedEmail.includes('.')) {
      setErrorMsg('Please enter a valid email address.');
      return;
    }

    setLoading(true);
    try {
      const res = await loginWithEmail(trimmedEmail, loginPassword);
      if (res.error) throw res.error;
      showToast('Welcome back! Successfully logged in.', 'success');
      handleCloseModal();
    } catch (err: any) {
      setLoginPassword('');
      setShowLoginPassword(false);
      setErrorMsg(err?.message || 'Invalid email or password.');
    } finally {
      setLoading(false);
    }
  };

  // Handle Signup Step 1: Send 6-Digit Email OTP
  const handleSignupStep1 = async (e: React.FormEvent) => {
    e.preventDefault();
    if (otpInFlightRef.current || loading) return;
    setErrorMsg('');

    if (signupHoneypot) {
      console.warn('Bot submission blocked via honeypot');
      setLoading(true);
      setTimeout(() => {
        setLoading(false);
        setErrorMsg('Verification failed. Please try again.');
      }, 1000);
      return;
    }

    if (usernameStatus !== 'valid') {
      setErrorMsg('Please enter a valid and available User ID.');
      return;
    }

    const emailValidation = validateOtpRecipientEmail(signupEmail);
    if (!emailValidation.valid) {
      setErrorMsg(emailValidation.error || 'Please enter a valid email address.');
      return;
    }
    const cleanEmail = emailValidation.cleanEmail;

    const passwordErr = validateSignupPassword(signupPassword);
    if (passwordErr) {
      setErrorMsg(passwordErr);
      return;
    }

    const remainingWait = getRemainingOtpCooldown('signup', cleanEmail);
    if (remainingWait > 0) {
      setCountdown(remainingWait);
      setErrorMsg(`Please wait ${remainingWait} seconds before requesting another verification code.`);
      return;
    }

    otpInFlightRef.current = true;
    setLoading(true);
    try {
      const res: any = await signupWithEmail(cleanEmail, signupPassword, signupUsername);
      if (res.error) {
        const retrySecs = Number(res.retryAfterSeconds || 0);
        if (retrySecs > 0) {
          setOtpCooldown('signup', retrySecs, cleanEmail);
          setCountdown(retrySecs);
        } else {
          clearOtpCooldown('signup', cleanEmail);
          setCountdown(0);
        }
        throw res.error;
      }

      if (res.data?.user?.identities && res.data.user.identities.length === 0) {
        clearOtpCooldown('signup', cleanEmail);
        setCountdown(0);
        setErrorMsg('This email is already registered. Please click "Sign In" or "Continue with Google".');
        return;
      }

      const nextCooldown =
        typeof res.retryAfterSeconds === 'number' && res.retryAfterSeconds > 0
          ? res.retryAfterSeconds
          : OTP_COOLDOWN_SECONDS;
      setOtpCooldown('signup', nextCooldown, cleanEmail);
      setSignupOtpCode('');
      setSignupStep(2);
      setCountdown(nextCooldown);
      showToast(`Verification email request accepted for ${cleanEmail}. Check your inbox or spam folder.`, 'success');
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to initialize account.');
    } finally {
      otpInFlightRef.current = false;
      setLoading(false);
    }
  };

  // Handle Signup Step 2: Verify OTP
  const handleVerifyOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    if (loading) return;
    setErrorMsg('');

    const token = signupOtpCode.trim();
    if (!token || token.length < 6) {
      setErrorMsg('Please enter the full 6-digit verification code.');
      return;
    }

    setLoading(true);
    try {
      const res = await verifyEmailOtp(normalizeAuthEmail(signupEmail), token, signupUsername, signupPassword);
      if (res.error) throw res.error;

      showToast('Account successfully created & verified! Welcome to EarnFlow.', 'success');
      handleCloseModal();
    } catch (err: any) {
      setSignupOtpCode('');
      setErrorMsg(err?.message || 'Invalid or expired verification code. Please try again.');
    } finally {
      setLoading(false);
    }
  };

  // Handle Resend OTP (Uses dedicated resendSignupOtp instead of repeating signUp)
  const handleResendOtp = async () => {
    if (!canResend || otpInFlightRef.current || loading) return;
    setErrorMsg('');

    const emailValidation = validateOtpRecipientEmail(signupEmail);
    if (!emailValidation.valid) {
      setErrorMsg(emailValidation.error || 'Please enter a valid email address.');
      return;
    }
    const cleanEmail = emailValidation.cleanEmail;

    const remainingWait = getRemainingOtpCooldown('resend_signup', cleanEmail);
    if (remainingWait > 0) {
      setCountdown(remainingWait);
      setErrorMsg(`Please wait ${remainingWait} seconds before requesting another verification code.`);
      return;
    }

    otpInFlightRef.current = true;
    setLoading(true);
    try {
      const res: any = await resendSignupOtp(cleanEmail);
      if (res.error) {
        const retrySecs = Number(res.retryAfterSeconds || 0);
        if (retrySecs > 0) {
          setOtpCooldown('resend_signup', retrySecs, cleanEmail);
          setCountdown(retrySecs);
        }
        throw res.error;
      }
      const nextCooldown = Number(res.retryAfterSeconds || OTP_COOLDOWN_SECONDS);
      setOtpCooldown('resend_signup', nextCooldown, cleanEmail);
      setCountdown(nextCooldown);
      showToast('New verification email request accepted. Check your inbox or spam folder.', 'success');
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to resend code. Please wait a moment.');
    } finally {
      otpInFlightRef.current = false;
      setLoading(false);
    }
  };

  // Handle Forgot Password Step 1: Send 6-digit OTP code to registered email
  const handleForgotStep1 = async (e: React.FormEvent) => {
    e.preventDefault();
    if (otpInFlightRef.current || loading) return;
    setErrorMsg('');

    const emailValidation = validateOtpRecipientEmail(forgotEmail);
    if (!emailValidation.valid) {
      setErrorMsg(emailValidation.error || 'Please enter your registered email address.');
      return;
    }
    const cleanEmail = emailValidation.cleanEmail;

    const remainingWait = getRemainingOtpCooldown('recovery', cleanEmail);
    if (remainingWait > 0) {
      setForgotCountdown(remainingWait);
      setErrorMsg(`Please wait ${remainingWait} seconds before requesting another password reset code.`);
      return;
    }

    otpInFlightRef.current = true;
    setLoading(true);
    try {
      const res: any = await requestPasswordReset(cleanEmail);
      if (res.error || !res.success) {
        const retrySecs = Number(res.retryAfterSeconds || 0);
        if (retrySecs > 0) {
          setOtpCooldown('recovery', retrySecs, cleanEmail);
          setForgotCountdown(retrySecs);
        }
        throw res.error || new Error('Failed to send password reset code.');
      }
      const nextCooldown = Number(res.retryAfterSeconds || OTP_COOLDOWN_SECONDS);
      setOtpCooldown('recovery', nextCooldown, cleanEmail);
      setForgotOtpCode('');
      setNewPassword('');
      setConfirmPassword('');
      setForgotStep(2);
      setForgotCountdown(nextCooldown);
      showToast(`Password reset OTP request accepted for ${cleanEmail}. Check your inbox or spam folder.`, 'success');
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to send password reset code.');
    } finally {
      otpInFlightRef.current = false;
      setLoading(false);
    }
  };

  // Handle Forgot Password Step 2: Verify OTP and Set New Password
  const handleForgotStep2 = async (e: React.FormEvent) => {
    e.preventDefault();
    if (loading) return;
    setErrorMsg('');

    if (!forgotOtpCode || forgotOtpCode.trim().length < 6) {
      setErrorMsg('Please enter the 6-digit verification code.');
      return;
    }
    const newPwdErr = validateSignupPassword(newPassword);
    if (newPwdErr) {
      setErrorMsg(newPwdErr);
      return;
    }
    if (newPassword !== confirmPassword) {
      setErrorMsg('Passwords do not match. Please re-enter.');
      return;
    }

    setLoading(true);
    try {
      const res = await verifyPasswordResetOtp(normalizeAuthEmail(forgotEmail), forgotOtpCode.trim(), newPassword);
      if (res.error || !res.success) throw res.error;
      showToast('Password successfully reset! Welcome back.', 'success');
      handleCloseModal();
      setAuthMode('login');
    } catch (err: any) {
      setForgotOtpCode('');
      setNewPassword('');
      setConfirmPassword('');
      setShowNewPassword(false);
      setErrorMsg(err?.message || 'Invalid or expired OTP code. Please try again.');
    } finally {
      setLoading(false);
    }
  };

  const handleResendForgotOtp = async () => {
    if (!forgotCanResend || otpInFlightRef.current || loading) return;
    setErrorMsg('');

    const emailValidation = validateOtpRecipientEmail(forgotEmail);
    if (!emailValidation.valid) {
      setErrorMsg(emailValidation.error || 'Please enter a valid email address.');
      return;
    }
    const cleanEmail = emailValidation.cleanEmail;

    const remainingWait = getRemainingOtpCooldown('recovery', cleanEmail);
    if (remainingWait > 0) {
      setForgotCountdown(remainingWait);
      setErrorMsg(`Please wait ${remainingWait} seconds before requesting another password reset code.`);
      return;
    }

    otpInFlightRef.current = true;
    setLoading(true);
    try {
      const res: any = await requestPasswordReset(cleanEmail);
      if (res.error || !res.success) {
        const retrySecs = Number(res.retryAfterSeconds || 0);
        if (retrySecs > 0) {
          setOtpCooldown('recovery', retrySecs, cleanEmail);
          setForgotCountdown(retrySecs);
        }
        throw res.error || new Error('Failed to resend code.');
      }
      const nextCooldown = Number(res.retryAfterSeconds || OTP_COOLDOWN_SECONDS);
      setOtpCooldown('recovery', nextCooldown, cleanEmail);
      setForgotCountdown(nextCooldown);
      showToast('New password reset OTP request accepted. Check your inbox or spam folder.', 'success');
    } catch (err: any) {
      setErrorMsg(err?.message || 'Failed to resend code.');
    } finally {
      otpInFlightRef.current = false;
      setLoading(false);
    }
  };

  // Handle Google OAuth Login
  const handleGoogleLogin = async () => {
    setErrorMsg('');
    try {
      setLoading(true);
      const res: any = await loginWithGoogle();
      if (res?.error) throw res.error;
    } catch (err: any) {
      setErrorMsg(err?.message || 'Google sign in failed');
      setLoading(false);
    }
  };

  return (
    <div
      data-testid="auth-modal-backdrop"
      onClick={handleCloseModal}
      className="fixed inset-0 z-50 flex items-center justify-center p-2.5 xs:p-4 bg-black/85 backdrop-blur-md animate-in fade-in duration-200"
    >
      <div
        role="dialog"
        aria-modal="true"
        data-testid="auth-modal-dialog"
        className="w-full max-w-[550px] bg-[#0f131c] border border-[rgba(245,196,81,0.3)] rounded-2xl shadow-2xl overflow-hidden animate-in zoom-in-95 duration-200 no-scrollbar flex flex-col max-h-[94vh] overflow-y-auto"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Modal Header */}
        <div className="px-4 xs:px-6 py-3 xs:py-3.5 border-b border-[#1e232f] flex items-center justify-between bg-gradient-to-b from-[#141924] to-[#0f131c]">
          <div className="flex items-center gap-2.5 xs:gap-3">
            <div className="w-8 xs:w-9 h-8 xs:h-9 rounded-full p-0.5 shadow-md shrink-0">
              <img src="/logo.png" alt="EarnFlow.in" className="w-full h-full rounded-full object-cover border border-[#ffd700]/40" />
            </div>
            <div>
              <h3 className="font-display font-bold text-sm xs:text-base text-white">
                {authMode === 'login' 
                  ? 'Sign In to EarnFlow.in' 
                  : authMode === 'forgot'
                    ? (forgotStep === 1 ? 'Reset Your Password' : 'Enter OTP & Set New Password')
                    : signupStep === 2 
                      ? 'Verify Your Email OTP' 
                      : 'Create VIP Account'}
              </h3>
              <p className="text-[10px] xs:text-[11px] text-[#9b8f7c]">
                {authMode === 'forgot'
                  ? (forgotStep === 1 ? 'Step 1 of 2: Enter registered email' : 'Step 2 of 2: Verify code & new password')
                  : signupStep === 2 ? 'Step 2 of 2: OTP Verification' : 'USDT Secure Lottery Platform'}
              </p>
            </div>
          </div>
          <button
            type="button"
            data-testid="auth-modal-close-btn"
            aria-label="Close authentication modal"
            onClick={handleCloseModal}
            className="w-7 h-7 rounded-lg bg-[#191f2c] hover:bg-[#252d3d] text-[#8b92a2] hover:text-white flex items-center justify-center transition-colors cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Tab switchers (visible across Sign In & Create Account, including Step 2 OTP to prevent flow lock-in) */}
        {authMode !== 'forgot' && (
          <div className="grid grid-cols-2 p-1 bg-[#0b0e14] mx-3.5 xs:mx-6 mt-3 rounded-xl border border-[#1e232f]">
            <button
              type="button"
              data-testid="auth-tab-login"
              onClick={() => switchAuthMode('login')}
              className={`py-1.5 rounded-lg text-xs font-bold transition-all cursor-pointer ${
                authMode === 'login'
                  ? 'bg-gradient-to-r from-[#ffd700] to-[#f5c451] text-[#0b0e14] shadow-sm'
                  : 'text-[#8b92a2] hover:text-white'
              }`}
            >
              Sign In
            </button>
            <button
              type="button"
              data-testid="auth-tab-signup"
              onClick={() => switchAuthMode('signup')}
              className={`py-1.5 rounded-lg text-xs font-bold transition-all cursor-pointer ${
                authMode === 'signup'
                  ? 'bg-gradient-to-r from-[#ffd700] to-[#f5c451] text-[#0b0e14] shadow-sm'
                  : 'text-[#8b92a2] hover:text-white'
              }`}
            >
              Create Account
            </button>
          </div>
        )}

        {/* Modal Form Body */}
        <div className="p-5 xs:p-6 pt-3 space-y-3 no-scrollbar min-h-[350px] flex flex-col justify-between">
          
          {errorMsg && (
            <div
              role="alert"
              data-testid="auth-error-banner"
              className="p-2.5 rounded-xl bg-red-950/40 border border-red-500/40 text-red-300 text-xs flex items-center gap-2"
            >
              <AlertCircle className="w-4 h-4 shrink-0 text-red-400" />
              <span>{errorMsg}</span>
            </div>
          )}

          {/* ============================================================== */}
          {/* TAB 1: SIGN IN MODE                                            */}
          {/* ============================================================== */}
          {authMode === 'login' && (
            <div className="space-y-3 flex-1 flex flex-col justify-between">
              <button
                type="button"
                onClick={handleGoogleLogin}
                disabled={loading}
                className="w-full py-2.5 px-4 rounded-xl bg-[#171c28] hover:bg-[#1e2536] border border-[#2d374d] text-white text-xs font-bold flex items-center justify-center gap-3 transition-all shadow-sm cursor-pointer disabled:opacity-50"
              >
                <svg className="w-4 h-4 shrink-0" viewBox="0 0 24 24">
                  <path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z"/>
                  <path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"/>
                  <path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l2.85-2.22.81-.63z"/>
                  <path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06l3.66 2.84c.87-2.6 3.3-4.52 6.16-4.52z"/>
                </svg>
                <span>Continue with Google</span>
              </button>

              <div className="flex items-center gap-3 my-1">
                <div className="flex-1 h-px bg-[#1e232f]" />
                <span className="text-[10px] font-mono-numbers text-[#64748b] uppercase tracking-wider">
                  Or with Email & Password
                </span>
                <div className="flex-1 h-px bg-[#1e232f]" />
              </div>

              <form
                key="login-form"
                id="auth-login-form"
                name="login"
                onSubmit={handleLoginSubmit}
                noValidate
                className="space-y-3"
              >
                <div>
                  <label htmlFor="auth-login-email" className="block text-[11px] font-semibold text-[#8b92a2] mb-1">
                    Email Address
                  </label>
                  <div className="relative">
                    <Mail className="w-4 h-4 text-[#64748b] absolute left-3.5 top-1/2 -translate-y-1/2" />
                    <input
                      id="auth-login-email"
                      name="username"
                      type="email"
                      autoComplete="username"
                      data-testid="auth-login-email"
                      value={loginEmail}
                      onChange={(e) => setLoginEmail(e.target.value)}
                      placeholder="name@example.com"
                      className="w-full bg-[#0b0e14] border border-[#232938] focus:border-[#ffd700] rounded-xl pl-10 pr-3 py-2 text-xs text-white outline-none transition-colors"
                      required
                    />
                  </div>
                </div>

                <div>
                  <label htmlFor="auth-login-password" className="block text-[11px] font-semibold text-[#8b92a2] mb-1">
                    Password
                  </label>
                  <div className="relative">
                    <Lock className="w-4 h-4 text-[#64748b] absolute left-3.5 top-1/2 -translate-y-1/2" />
                    <input
                      id="auth-login-password"
                      name="password"
                      type={showLoginPassword ? 'text' : 'password'}
                      autoComplete="current-password"
                      data-testid="auth-login-password"
                      value={loginPassword}
                      onChange={(e) => setLoginPassword(e.target.value)}
                      placeholder="••••••••"
                      className="w-full bg-[#0b0e14] border border-[#232938] focus:border-[#ffd700] rounded-xl pl-10 pr-10 py-2 text-xs text-white outline-none transition-colors"
                      required
                    />
                    <button
                      type="button"
                      data-testid="auth-login-toggle-password"
                      aria-label={showLoginPassword ? 'Hide login password' : 'Show login password'}
                      onClick={() => setShowLoginPassword((prev) => !prev)}
                      className="absolute right-3 top-1/2 -translate-y-1/2 text-[#64748b] hover:text-[#ffd700] transition-colors cursor-pointer"
                      tabIndex={-1}
                    >
                      {showLoginPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                    </button>
                  </div>
                </div>

                <div className="flex items-center justify-end">
                  <button
                    type="button"
                    data-testid="auth-forgot-link"
                    onClick={() => switchAuthMode('forgot')}
                    className="text-[11px] text-[#ffd700] hover:underline cursor-pointer font-medium"
                  >
                    Forgot Password?
                  </button>
                </div>

                <button
                  type="submit"
                  data-testid="auth-login-submit"
                  disabled={loading}
                  className="w-full mt-2 py-2.5 rounded-xl btn-gold text-xs font-bold flex items-center justify-center gap-2 cursor-pointer disabled:opacity-50 shadow-md"
                >
                  {loading ? (
                    <Loader2 className="w-4 h-4 animate-spin" />
                  ) : (
                    <>
                      <LogIn className="w-4 h-4" />
                      <span>Sign In</span>
                    </>
                  )}
                </button>
              </form>
            </div>
          )}

          {/* ============================================================== */}
          {/* TAB: FORGOT PASSWORD (STEP 1: EMAIL, STEP 2: OTP & NEW PWD)    */}
          {/* ============================================================== */}
          {authMode === 'forgot' && (
            <div className="space-y-4 flex-1 flex flex-col justify-between">
              {forgotStep === 1 ? (
                <form
                  key="forgot-step1-form"
                  id="auth-forgot-email-form"
                  name="forgot-password"
                  onSubmit={handleForgotStep1}
                  noValidate
                  className="space-y-4"
                >
                  <div className="p-3 rounded-xl bg-amber-500/10 border border-amber-500/25 text-xs text-amber-200/90 leading-relaxed">
                    Enter the email registered with your account. A 6-digit OTP verification code will be sent to your inbox to reset your password.
                  </div>

                  <div>
                    <label htmlFor="auth-forgot-email" className="block text-[11px] font-semibold text-[#8b92a2] mb-1">
                      Registered Email Address
                    </label>
                    <div className="relative">
                      <Mail className="w-4 h-4 text-[#64748b] absolute left-3.5 top-1/2 -translate-y-1/2" />
                      <input
                        id="auth-forgot-email"
                        name="recovery-email"
                        type="email"
                        autoComplete="email"
                        data-testid="auth-forgot-email"
                        value={forgotEmail}
                        onChange={(e) => setForgotEmail(e.target.value)}
                        placeholder="name@example.com"
                        className="w-full bg-[#0b0e14] border border-[#232938] focus:border-[#ffd700] rounded-xl pl-10 pr-3 py-2.5 text-xs text-white outline-none transition-colors"
                        required
                        autoFocus
                      />
                    </div>
                  </div>

                  <button
                    type="submit"
                    data-testid="auth-forgot-step1-submit"
                    disabled={loading}
                    className="btn-gold w-full py-3 rounded-xl text-xs font-bold flex items-center justify-center gap-2 cursor-pointer disabled:opacity-50 shadow-md"
                  >
                    {loading ? (
                      <Loader2 className="w-4 h-4 animate-spin" />
                    ) : (
                      <>
                        <KeyRound className="w-4 h-4" />
                        <span>Send 6-Digit Reset OTP</span>
                      </>
                    )}
                  </button>

                  <div className="text-center pt-2">
                    <button
                      type="button"
                      data-testid="auth-forgot-back-to-login"
                      onClick={() => switchAuthMode('login')}
                      className="text-xs text-[#8b92a2] hover:text-[#ffd700] cursor-pointer transition-colors"
                    >
                      ← Back to Sign In
                    </button>
                  </div>
                </form>
              ) : (
                <form
                  key="forgot-step2-form"
                  id="auth-forgot-reset-form"
                  name="reset-password"
                  onSubmit={handleForgotStep2}
                  noValidate
                  className="space-y-3.5"
                >
                  <div className="p-3 rounded-xl bg-emerald-500/10 border border-emerald-500/25 text-xs text-emerald-300 leading-relaxed">
                    6-digit verification code sent to <strong>{forgotEmail}</strong>. Enter the OTP code and your new password below.
                  </div>

                  <div>
                    <div className="flex items-center justify-between text-[11px] font-semibold mb-1">
                      <label htmlFor="auth-forgot-otp-code" className="text-[#8b92a2]">
                        6-Digit Verification Code
                      </label>
                      {forgotCanResend ? (
                        <button
                          type="button"
                          disabled={loading || !forgotCanResend}
                          onClick={handleResendForgotOtp}
                          className={`text-[#ffd700] hover:underline ${loading ? 'opacity-50 cursor-not-allowed' : 'cursor-pointer'}`}
                        >
                          Resend Code
                        </button>
                      ) : (
                        <span className="font-mono-numbers text-[#64748b]">
                          Resend in {forgotCountdown}s
                        </span>
                      )}
                    </div>
                    <input
                      id="auth-forgot-otp-code"
                      name="recovery-otp"
                      type="text"
                      inputMode="numeric"
                      autoComplete="one-time-code"
                      data-testid="auth-forgot-otp-input"
                      maxLength={6}
                      value={forgotOtpCode}
                      onChange={(e) => setForgotOtpCode(e.target.value.replace(/\D/g, '').slice(0, 6))}
                      placeholder="e.g. 583920"
                      className="w-full bg-[#0b0e14] border border-[#232938] focus:border-[#ffd700] rounded-xl px-4 py-2.5 text-center font-mono-numbers font-bold text-lg tracking-widest text-[#ffd700] outline-none"
                      required
                      autoFocus
                    />
                  </div>

                  <div>
                    <label htmlFor="auth-forgot-new-password" className="block text-[11px] font-semibold text-[#8b92a2] mb-1">
                      New Password (min 8 characters)
                    </label>
                    <div className="relative">
                      <Lock className="w-4 h-4 text-[#64748b] absolute left-3.5 top-1/2 -translate-y-1/2" />
                      <input
                        id="auth-forgot-new-password"
                        name="new-password"
                        type={showNewPassword ? 'text' : 'password'}
                        autoComplete="new-password"
                        data-testid="auth-forgot-new-password"
                        value={newPassword}
                        onChange={(e) => setNewPassword(e.target.value)}
                        placeholder="••••••••"
                        minLength={8}
                        className="w-full bg-[#0b0e14] border border-[#232938] focus:border-[#ffd700] rounded-xl pl-10 pr-10 py-2.5 text-xs text-white outline-none"
                        required
                      />
                      <button
                        type="button"
                        data-testid="auth-forgot-toggle-password"
                        aria-label={showNewPassword ? 'Hide new password' : 'Show new password'}
                        onClick={() => setShowNewPassword((prev) => !prev)}
                        className="absolute right-3 top-1/2 -translate-y-1/2 text-[#64748b] hover:text-[#ffd700] cursor-pointer"
                        tabIndex={-1}
                      >
                        {showNewPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                      </button>
                    </div>
                  </div>

                  <div>
                    <label htmlFor="auth-forgot-confirm-password" className="block text-[11px] font-semibold text-[#8b92a2] mb-1">
                      Confirm New Password
                    </label>
                    <div className="relative">
                      <Lock className="w-4 h-4 text-[#64748b] absolute left-3.5 top-1/2 -translate-y-1/2" />
                      <input
                        id="auth-forgot-confirm-password"
                        name="confirm-new-password"
                        type={showNewPassword ? 'text' : 'password'}
                        autoComplete="new-password"
                        data-testid="auth-forgot-confirm-password"
                        value={confirmPassword}
                        onChange={(e) => setConfirmPassword(e.target.value)}
                        placeholder="••••••••"
                        minLength={8}
                        className="w-full bg-[#0b0e14] border border-[#232938] focus:border-[#ffd700] rounded-xl pl-10 pr-3 py-2.5 text-xs text-white outline-none"
                        required
                      />
                    </div>
                  </div>

                  <button
                    type="submit"
                    data-testid="auth-forgot-step2-submit"
                    disabled={loading}
                    className="btn-gold w-full py-3 rounded-xl text-xs font-bold flex items-center justify-center gap-2 cursor-pointer disabled:opacity-50 shadow-md mt-2"
                  >
                    {loading ? (
                      <Loader2 className="w-4 h-4 animate-spin" />
                    ) : (
                      <>
                        <CheckCircle2 className="w-4 h-4" />
                        <span>Confirm & Reset Password</span>
                      </>
                    )}
                  </button>

                  <div className="text-center pt-2">
                    <button
                      type="button"
                      data-testid="auth-forgot-step2-back-to-login"
                      onClick={() => switchAuthMode('login')}
                      className="text-xs text-[#8b92a2] hover:text-[#ffd700] cursor-pointer transition-colors"
                    >
                      ← Back to Sign In
                    </button>
                  </div>
                </form>
              )}
            </div>
          )}

          {/* ============================================================== */}
          {/* TAB 2: SIGN UP - STEP 1 (Credentials & Unique User ID)         */}
          {/* ============================================================== */}
          {authMode === 'signup' && signupStep === 1 && (
            <div className="space-y-3 flex-1 flex flex-col justify-between">
              <button
                type="button"
                onClick={handleGoogleLogin}
                disabled={loading}
                className="w-full py-2.5 px-4 rounded-xl bg-[#171c28] hover:bg-[#1e2536] border border-[#2d374d] text-white text-xs font-bold flex items-center justify-center gap-3 transition-all shadow-sm cursor-pointer disabled:opacity-50"
              >
                <svg className="w-4 h-4 shrink-0" viewBox="0 0 24 24">
                  <path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z"/>
                  <path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"/>
                  <path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l2.85-2.22.81-.63z"/>
                  <path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06l3.66 2.84c.87-2.6 3.3-4.52 6.16-4.52z"/>
                </svg>
                <span>Continue with Google</span>
              </button>

              <div className="flex items-center gap-3 my-1">
                <div className="flex-1 h-px bg-[#1e232f]" />
                <span className="text-[10px] font-mono-numbers text-[#64748b] uppercase tracking-wider">
                  Or Create with Email & User ID
                </span>
                <div className="flex-1 h-px bg-[#1e232f]" />
              </div>

              <form
                key="signup-step1-form"
                id="auth-signup-form"
                name="signup"
                onSubmit={handleSignupStep1}
                noValidate
                className="space-y-2.5"
              >
                <div style={{ position: 'absolute', opacity: 0, pointerEvents: 'none', height: 0, width: 0, overflow: 'hidden' }} aria-hidden="true">
                  <input
                    type="text"
                    name="contact_verification_security"
                    value={signupHoneypot}
                    onChange={(e) => setSignupHoneypot(e.target.value)}
                    tabIndex={-1}
                    autoComplete="off"
                  />
                </div>

                <div>
                  <label htmlFor="auth-signup-email" className="block text-[11px] font-semibold text-[#8b92a2] mb-1">
                    Email Address (For OTP Verification)
                  </label>
                  <div className="relative">
                    <Mail className="w-4 h-4 text-[#64748b] absolute left-3.5 top-1/2 -translate-y-1/2" />
                    <input
                      id="auth-signup-email"
                      name="email"
                      type="email"
                      autoComplete="email"
                      data-testid="auth-signup-email"
                      value={signupEmail}
                      onChange={(e) => {
                        setSignupEmail(e.target.value);
                        if (errorMsg) setErrorMsg('');
                      }}
                      placeholder="name@example.com"
                      className="w-full bg-[#0b0e14] border border-[#232938] focus:border-[#ffd700] rounded-xl pl-10 pr-3 py-2 text-xs text-white outline-none transition-colors"
                      required
                    />
                  </div>
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  <div>
                    <div className="flex items-center justify-between mb-1">
                      <label htmlFor="auth-signup-username" className="text-[11px] font-semibold text-[#8b92a2]">
                        User ID / Username
                      </label>
                      <span className="text-[10px] text-[#64748b]">
                        (a-z, 0-9, _, @)
                      </span>
                    </div>
                    <div className="relative">
                      <AtSign className="w-4 h-4 text-[#64748b] absolute left-3.5 top-1/2 -translate-y-1/2" />
                      <input
                        id="auth-signup-username"
                        name="nickname"
                        type="text"
                        autoComplete="nickname"
                        data-testid="auth-signup-username"
                        value={signupUsername}
                        onChange={handleUsernameChange}
                        placeholder="e.g. Satoshi_99"
                        maxLength={20}
                        className={`w-full bg-[#0b0e14] border rounded-xl pl-10 pr-9 py-2 text-xs text-white font-mono-numbers outline-none transition-colors ${
                          usernameStatus === 'valid'
                            ? 'border-[#05d5aa] focus:border-[#05d5aa]'
                            : usernameStatus === 'invalid'
                              ? 'border-red-500 focus:border-red-500'
                              : 'border-[#232938] focus:border-[#ffd700]'
                        }`}
                        required
                      />

                      <div className="absolute right-3 top-1/2 -translate-y-1/2">
                        {usernameStatus === 'checking' && (
                          <Loader2 className="w-4 h-4 text-[#ffd700] animate-spin" />
                        )}
                        {usernameStatus === 'valid' && (
                          <CheckCircle2 className="w-4 h-4 text-[#05d5aa]" />
                        )}
                        {usernameStatus === 'invalid' && (
                          <AlertCircle className="w-4 h-4 text-red-400" />
                        )}
                      </div>
                    </div>

                    {usernameMsg && (
                      <div className={`mt-1 text-[10px] flex items-center gap-1 font-medium truncate ${
                        usernameStatus === 'valid' 
                          ? 'text-[#05d5aa]' 
                          : usernameStatus === 'invalid' 
                            ? 'text-red-400' 
                            : 'text-[#9b8f7c]'
                      }`}>
                        {usernameMsg}
                      </div>
                    )}
                  </div>

                  <div>
                    <div className="flex items-center justify-between mb-1">
                      <label htmlFor="auth-signup-password" className="text-[11px] font-semibold text-[#8b92a2]">
                        Password
                      </label>
                      <span className="text-[10px] text-[#64748b]">
                        (Min. 8 chars)
                      </span>
                    </div>
                    <div className="relative">
                      <Lock className="w-4 h-4 text-[#64748b] absolute left-3.5 top-1/2 -translate-y-1/2" />
                      <input
                        id="auth-signup-password"
                        name="new-password"
                        type={showSignupPassword ? 'text' : 'password'}
                        autoComplete="new-password"
                        data-testid="auth-signup-password"
                        value={signupPassword}
                        onChange={(e) => {
                          setSignupPassword(e.target.value);
                          if (errorMsg) setErrorMsg('');
                        }}
                        placeholder="••••••••"
                        minLength={8}
                        className="w-full bg-[#0b0e14] border border-[#232938] focus:border-[#ffd700] rounded-xl pl-10 pr-10 py-2 text-xs text-white outline-none transition-colors"
                        required
                      />
                      <button
                        type="button"
                        data-testid="auth-signup-toggle-password"
                        aria-label={showSignupPassword ? 'Hide signup password' : 'Show signup password'}
                        onClick={() => setShowSignupPassword((prev) => !prev)}
                        className="absolute right-3 top-1/2 -translate-y-1/2 text-[#64748b] hover:text-[#ffd700] transition-colors cursor-pointer"
                        tabIndex={-1}
                      >
                        {showSignupPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                      </button>
                    </div>
                    <div className="mt-1 text-[10px] text-[#64748b]">
                      Minimum 8 characters required
                    </div>
                  </div>
                </div>

                <button
                  type="submit"
                  data-testid="auth-signup-submit"
                  disabled={loading || usernameStatus !== 'valid'}
                  className="w-full mt-1 py-2.5 rounded-xl btn-gold text-xs font-bold flex items-center justify-center gap-2 cursor-pointer disabled:opacity-50 shadow-md"
                >
                  {loading ? (
                    <Loader2 className="w-4 h-4 animate-spin" />
                  ) : (
                    <>
                      <span>Next: Verify Email OTP</span>
                      <ArrowRight className="w-4 h-4" />
                    </>
                  )}
                </button>
              </form>
            </div>
          )}

          {/* ============================================================== */}
          {/* TAB 2: SIGN UP - STEP 2 (Email OTP Verification)               */}
          {/* ============================================================== */}
          {authMode === 'signup' && signupStep === 2 && (
            <form
              key="signup-step2-otp-form"
              id="auth-signup-otp-form"
              name="signup-otp"
              onSubmit={handleVerifyOtp}
              noValidate
              className="space-y-4 pt-1"
            >
              <div className="p-3.5 rounded-xl bg-[#141924] border border-[#232938] text-center space-y-1">
                <div className="w-9 h-9 rounded-full bg-[rgba(5,213,170,0.15)] text-[#05d5aa] flex items-center justify-center mx-auto mb-1">
                  <KeyRound className="w-4 h-4" />
                </div>
                <div className="text-xs font-bold text-white">
                  6-Digit OTP Sent to Email
                </div>
                <div className="text-[11px] font-mono-numbers text-[#05d5aa]">
                  {signupEmail}
                </div>
                <p className="text-[10px] text-[#9b8f7c] pt-1">
                  User ID: <strong className="text-white">@{signupUsername}</strong>
                </p>
              </div>

              <div>
                <label htmlFor="auth-signup-otp-code" className="block text-center text-xs font-semibold text-[#8b92a2] mb-2">
                  Enter 6-Digit Verification Code:
                </label>
                <input
                  id="auth-signup-otp-code"
                  name="otp"
                  type="text"
                  inputMode="numeric"
                  autoComplete="one-time-code"
                  data-testid="auth-signup-otp-input"
                  maxLength={6}
                  value={signupOtpCode}
                  onChange={(e) => setSignupOtpCode(e.target.value.replace(/\D/g, '').slice(0, 6))}
                  placeholder="123456"
                  autoFocus
                  className="w-full bg-[#0b0e14] border border-[rgba(245,196,81,0.4)] focus:border-[#ffd700] rounded-xl px-4 py-3 text-center text-white font-mono-numbers font-black text-2xl tracking-[8px] outline-none shadow-inner"
                  required
                />
              </div>

              <button
                type="submit"
                data-testid="auth-signup-otp-submit"
                disabled={loading || signupOtpCode.length < 6}
                className="w-full py-2.5 rounded-xl btn-gold text-xs font-bold flex items-center justify-center gap-2 cursor-pointer disabled:opacity-50 shadow-md"
              >
                {loading ? (
                  <Loader2 className="w-4 h-4 animate-spin" />
                ) : (
                  <>
                    <CheckCircle2 className="w-4 h-4" />
                    <span>Verify & Complete Registration</span>
                  </>
                )}
              </button>

              <div className="flex items-center justify-between text-xs pt-2 border-t border-[#1e232f]">
                <button
                  type="button"
                  data-testid="auth-signup-edit-details"
                  onClick={() => {
                    setSignupStep(1);
                    setSignupOtpCode('');
                    setErrorMsg('');
                  }}
                  className="text-[#9b8f7c] hover:text-white transition-colors cursor-pointer text-[11px]"
                >
                  ← Edit Details
                </button>

                <button
                  type="button"
                  data-testid="auth-signup-resend-otp"
                  disabled={!canResend || loading}
                  onClick={handleResendOtp}
                  className={`flex items-center gap-1 font-semibold text-[11px] transition-colors ${
                    canResend && !loading ? 'text-[#ffd700] hover:underline cursor-pointer' : 'text-[#64748b] cursor-not-allowed'
                  }`}
                >
                  <RotateCcw className="w-3 h-3" />
                  <span>{canResend ? 'Resend Code' : `Resend in ${countdown}s`}</span>
                </button>
              </div>
            </form>
          )}

          {/* Footer Notice & Explicit Cancel Action */}
          <div className="pt-2 border-t border-[#1e232f]/60 flex flex-col sm:flex-row items-center justify-between gap-2 text-[11px] text-[#64748b]">
            <div className="text-center sm:text-left leading-snug">
              After registering, you can paste or connect your <span className="text-[#ffd700] font-bold">TRC-20 USDT</span> wallet in your profile to participate.
            </div>
            <button
              type="button"
              data-testid="auth-modal-cancel-btn"
              onClick={handleCloseModal}
              className="shrink-0 px-3 py-1 rounded-lg bg-[#141924] hover:bg-[#1e2536] border border-[#232938] text-[#9b8f7c] hover:text-white text-[11px] font-semibold transition-colors cursor-pointer"
            >
              Cancel
            </button>
          </div>

        </div>
      </div>
    </div>
  );
}
