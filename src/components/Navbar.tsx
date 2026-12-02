import React, { useState, useRef, useEffect } from 'react';
import { useLottery } from '../context/LotteryContext';
import { useSoundFX } from '../hooks/useSoundFX';
import {
  Wallet,
  Menu,
  ChevronDown,
  User,
  LogIn,
  Coins,
  Bell,
  Sparkles,
  Volume2,
  VolumeX,
  Volume1,
  Flame,
  Ticket,
  Lock,
  Trophy,
  Gift,
  CheckCheck,
  MessageSquare,
  Megaphone,
  ArrowDownLeft,
  ArrowUpRight,
  ShieldCheck,
  BellOff,
  ExternalLink
} from 'lucide-react';

interface NavbarProps {
  onOpenProfile?: () => void;
  onToggleSidebar?: () => void;
  onOpenNotifications?: (threadId?: string | null) => void;
  onGoHome?: () => void;
  onSelectTab?: (tabId: string) => void;
  isInGameRoom?: boolean;
  isSidebarExpanded?: boolean;
}

export default function Navbar({
  onOpenProfile,
  onToggleSidebar,
  onOpenNotifications,
  onGoHome,
  onSelectTab,
  isInGameRoom = false,
  isSidebarExpanded = false
}: NavbarProps) {
  const {
    user,
    profile,
    wallet,
    activeTab,
    setActiveTab,
    setIsAuthModalOpen,
    requireAuth,
    showToast,
    isNativeApp,
    apkDirectDownloadUrl,
    unreadNotificationsCount = 0,
    userNotifications = [],
    markNotificationAsRead,
    markAllNotificationsAsRead
  } = useLottery();

  const {
    enabled: soundEnabled,
    volume: soundVolume,
    toggleSound,
    setVolume: setSoundVolume,
    playClick
  } = useSoundFX();

  const [showVolumeSlider, setShowVolumeSlider] = useState(false);
  const [showNotificationsMenu, setShowNotificationsMenu] = useState(false);
  const volumeMenuRef = useRef<HTMLDivElement | null>(null);
  const notifMenuRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    function handleClickOutside(e) {
      if (volumeMenuRef.current && !volumeMenuRef.current.contains(e.target)) {
        setShowVolumeSlider(false);
      }
      if (notifMenuRef.current && !notifMenuRef.current.contains(e.target)) {
        setShowNotificationsMenu(false);
      }
    }
    function handleKeyDown(e: KeyboardEvent) {
      if (e.key === 'Escape') {
        setShowVolumeSlider(false);
        setShowNotificationsMenu(false);
      }
    }
    document.addEventListener('mousedown', handleClickOutside);
    document.addEventListener('keydown', handleKeyDown);
    return () => {
      document.removeEventListener('mousedown', handleClickOutside);
      document.removeEventListener('keydown', handleKeyDown);
    };
  }, []);

  const isLoggedIn = !!user;

  const handleNavClick = (tabId) => {
    // Public tabs where unauthenticated visitors can freely navigate:
    const publicTabs = [
      'lotteries',
      'results',
      'support',
      'contact',
      'terms',
      'privacy',
      'responsible-gaming',
      'how-it-works',
      'rules',
      'faq',
      'refund-policy',
      'payment-policy',
      'disclaimer'
    ];
    if (!isLoggedIn && !publicTabs.includes(tabId)) {
      const tabNames: Record<string, string> = {
        tickets: 'My Tickets',
        transactions: 'Transaction History',
        wallet: 'USDT Wallet & Payouts',
        profile: 'User Profile',
        promotion: 'Promotions & Referral',
        rewards: 'Spin Wheel & Daily Rewards',
        'daily-bonus': 'Daily Bonus & Rewards',
        leaderboard: 'Leaderboard'
      };
      if (requireAuth) {
        requireAuth({ type: 'tab', tab: tabId }, `Please log in to access ${tabNames[tabId] || 'this section'}!`);
      } else {
        setIsAuthModalOpen(true);
        showToast(`Please log in to access ${tabNames[tabId] || 'this section'}!`, 'info');
      }
      return;
    }

    if (tabId === 'lotteries') {
      if (onGoHome) {
        onGoHome();
        return;
      }
    }

    if (tabId === 'profile') {
      if (onOpenProfile) {
        onOpenProfile();
        return;
      }
    }

    if (onSelectTab) {
      onSelectTab(tabId);
    } else {
      setActiveTab(tabId);
      window.scrollTo({ top: 0, behavior: 'smooth' });
    }
  };

  const usernameDisplay = profile?.username
    ? `@${profile.username}`
    : (user?.user_metadata?.username
      ? `@${user.user_metadata.username}`
      : (user?.email ? user.email.split('@')[0] : 'Profile'));

  return (
    <>
      {/* ======================================================== */}
      {/* 1. TOP HEADER                                            */}
      {/* ======================================================== */}
      <header
        data-testid="site-header"
        className={`sticky top-0 z-40 bg-[#0B0F19]/95 backdrop-blur-xl border-b border-[rgba(245,196,81,0.18)] ${isInGameRoom ? 'ef-room-navbar h-12 sm:h-14' : 'h-12 xs:h-13 sm:h-14'}`}
      >
        <div className="w-full h-full max-w-7xl 2xl:max-w-[1600px] 3xl:max-w-[1800px] 4k:max-w-[2000px] mx-auto px-2 max-[359px]:px-1.5 xs:px-3 sm:px-4 lg:px-6 xl:px-8">
          <div className={`flex items-center justify-between gap-1.5 min-w-0 h-full ${isInGameRoom ? 'ef-room-navbar-inner' : ''}`}>

            {/* LEFT: Sidebar Toggle & EarnFlow.in Branding */}
            <div className="flex items-center gap-1.5 max-[359px]:gap-1 xs:gap-2 sm:gap-2.5 shrink-0 min-w-0">

              {/* Sidebar Drawer Toggle (Mobile / Tablet / Desktop) */}
              <button
                type="button"
                onClick={onToggleSidebar}
                aria-expanded={isSidebarExpanded}
                data-sidebar-toggle="true"
                className="w-8 h-8 max-[359px]:w-7 max-[359px]:h-7 xs:w-8.5 xs:h-8.5 sm:w-9 sm:h-9 rounded-xl max-[359px]:rounded-lg bg-[#111827] hover:bg-[#151C2B] text-amber-400 hover:text-white flex items-center justify-center border border-[#1F2737] hover:border-amber-500/40 transition-colors cursor-pointer shrink-0 shadow-sm"
                title="Toggle Casino Navigation"
                aria-label="Toggle Casino Navigation"
              >
                <Menu className="w-4 h-4 max-[359px]:w-3.5 max-[359px]:h-3.5 xs:w-4.5 xs:h-4.5" />
              </button>

              {/* Brand Logo & Clean Name (Always visible together across all viewports) */}
              <div
                onClick={() => {
                  if (onGoHome) {
                    onGoHome();
                  } else {
                    handleNavClick('lotteries');
                  }
                }}
                className="flex items-center gap-1.5 max-[359px]:gap-1 xs:gap-2 sm:gap-2.5 cursor-pointer group shrink-0 select-none min-w-0"
                role="button"
                tabIndex={0}
                title="Return to EarnFlow.in Home Page"
              >
                <div className="w-7 h-7 max-[359px]:w-6 max-[359px]:h-6 xs:w-8 xs:h-8 sm:w-9 sm:h-9 rounded-full p-0.5 shadow-[0_0_12px_rgba(245,196,81,0.3)] group-hover:scale-105 transition-transform duration-200 flex items-center justify-center shrink-0">
                  <img
                    src="/logo.png"
                    alt="EarnFlow.in"
                    className="w-full h-full rounded-full object-cover border border-[#ffd700]/40"
                  />
                </div>

                <div className="flex flex-col justify-center shrink-0">
                  <span className="font-display font-extrabold text-[13px] max-[359px]:text-[11.5px] xs:text-[15px] sm:text-lg lg:text-xl tracking-tight text-white group-hover:text-[#ffd700] transition-colors leading-tight whitespace-nowrap shrink-0">
                    EarnFlow<span className="text-[#F5C451]">.in</span>
                  </span>
                  {/* Subtitle visible ONLY on xl (1280px+) where ample space exists */}
                  <span className="text-[10px] text-[#94A3B8] font-medium hidden xl:block leading-none mt-0.5 whitespace-nowrap">
                    Online Gaming Platform · USDT
                  </span>
                </div>
              </div>
            </div>

            {/* RIGHT: Desktop Controls (Wallet + Notifications + Profile) / Mobile Icons */}
            <div className="ef-navbar-actions flex items-center gap-1 xs:gap-1.5 sm:gap-2 min-w-0 shrink">

              {/* Master Audio FX Toggle & Volume Popover (Mobile & Desktop) */}
              <div className="relative flex items-center" ref={volumeMenuRef}>
                <button
                  onClick={() => {
                    toggleSound();
                    playClick();
                  }}
                  onContextMenu={(e) => {
                    e.preventDefault();
                    setShowVolumeSlider(prev => !prev);
                  }}
                  className={`w-8 h-8 max-[359px]:w-7 max-[359px]:h-7 xs:w-8.5 xs:h-8.5 sm:w-10 sm:h-10 rounded-xl max-[359px]:rounded-lg border flex items-center justify-center transition-all cursor-pointer relative shrink-0 shadow-sm ${soundEnabled
                    ? 'bg-[#10131A] hover:bg-[#151C2B] text-amber-400 border-[#2D3545] hover:border-amber-400/50 hover:shadow-[0_0_12px_rgba(245,196,81,0.2)]'
                    : 'bg-[#10131A] text-[#64748B] border-[#2D3545] hover:text-[#94A3B8] hover:border-slate-600'
                    }`}
                  title={soundEnabled ? `Sound FX On (${Math.round(soundVolume * 100)}%) — Tap to mute, right-click for volume` : 'Sound FX Muted — Tap to unmute'}
                  aria-label="Toggle Sound FX"
                >
                  {soundEnabled ? (
                    soundVolume > 0.4 ? <Volume2 className="w-4 h-4 max-[359px]:w-3.5 max-[359px]:h-3.5 text-amber-400" /> : <Volume1 className="w-4 h-4 max-[359px]:w-3.5 max-[359px]:h-3.5 text-amber-400" />
                  ) : (
                    <VolumeX className="w-4 h-4 max-[359px]:w-3.5 max-[359px]:h-3.5 text-[#64748B]" />
                  )}
                </button>

                {showVolumeSlider && (
                  <div className="absolute right-0 top-full mt-2 w-48 p-3 rounded-2xl bg-[#0B0F19]/95 backdrop-blur-xl border border-amber-500/30 shadow-2xl z-50 text-left animate-in fade-in zoom-in-95 duration-150">
                    <div className="flex items-center justify-between mb-2">
                      <span className="text-[11px] font-bold text-white uppercase tracking-wider">Sound Volume</span>
                      <span className="text-[11px] font-mono-numbers font-bold text-amber-400">
                        {soundEnabled ? `${Math.round(soundVolume * 100)}%` : 'MUTED'}
                      </span>
                    </div>
                    <input
                      type="range"
                      min="0"
                      max="1"
                      step="0.05"
                      value={soundEnabled ? soundVolume : 0}
                      onChange={(e) => {
                        const val = parseFloat(e.target.value);
                        if (!soundEnabled && val > 0) toggleSound();
                        setSoundVolume(val);
                      }}
                      className="w-full accent-amber-400 cursor-pointer h-1.5 bg-[#1F2737] rounded-lg appearance-none"
                    />
                    <div className="flex items-center justify-between mt-2.5 pt-2 border-t border-[#1F2737]">
                      <button
                        onClick={() => {
                          toggleSound();
                          playClick();
                        }}
                        className="text-[10px] text-amber-400 hover:text-white font-bold cursor-pointer"
                      >
                        {soundEnabled ? 'Mute' : 'Unmute'}
                      </button>
                      <button
                        onClick={() => setShowVolumeSlider(false)}
                        className="text-[10px] text-[#94A3B8] hover:text-white cursor-pointer"
                      >
                        Close
                      </button>
                    </div>
                  </div>
                )}
              </div>

              {isLoggedIn ? (
                <>
                  {/* USDT Balance Pill: Visible across all viewports without overflow */}
                  <div
                    data-testid="navbar-balance-pill"
                    onClick={() => handleNavClick('wallet')}
                    title={`${Number(wallet?.balance || 0).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })} USDT — Click to open Wallet`}
                    className="flex cursor-pointer bg-[#10131A] hover:bg-[#151C2B] border border-emerald-500/30 hover:border-emerald-400 rounded-xl max-[359px]:rounded-lg px-2 max-[359px]:px-1.5 sm:px-3 py-1 sm:py-1.5 items-center gap-1 max-[359px]:gap-0.5 sm:gap-1.5 transition-all shadow-inner min-w-0 max-w-[175px] sm:max-w-none shrink"
                  >
                    <Coins className="w-3 h-3 max-[359px]:w-2.5 max-[359px]:h-2.5 sm:w-3.5 sm:h-3.5 text-emerald-400 shrink-0" />
                    <span className="font-mono-numbers font-bold text-[10px] sm:text-sm text-emerald-400 whitespace-nowrap truncate min-w-0">
                      {Number(wallet?.balance || 0).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                    </span>
                    <span className="text-[8.5px] sm:text-xs text-emerald-400 font-extrabold font-mono-numbers shrink-0">
                      USDT
                    </span>
                  </div>

                  {/* Realtime Notifications Bell + Quick Dropdown (Mobile & Desktop) */}
                  <div className="relative shrink-0" ref={notifMenuRef}>
                    <button
                      type="button"
                      data-testid="navbar-notifications-bell"
                      onClick={() => {
                        setShowVolumeSlider(false);
                        setShowNotificationsMenu(prev => !prev);
                      }}
                      aria-expanded={showNotificationsMenu}
                      aria-haspopup="true"
                      className={`flex w-8 h-8 max-[359px]:w-7 max-[359px]:h-7 xs:w-8.5 xs:h-8.5 sm:w-9 sm:h-9 rounded-xl max-[359px]:rounded-lg bg-[#10131A] hover:bg-[#151C2B] border items-center justify-center transition-colors cursor-pointer relative shrink-0 shadow-sm ${
                        showNotificationsMenu
                          ? 'border-amber-400/70 text-amber-300 bg-[#151C2B]'
                          : 'border-[#2D3545] hover:border-amber-400/50 text-[#94A3B8] hover:text-amber-300'
                      }`}
                      title={unreadNotificationsCount > 0 ? `${unreadNotificationsCount} unread notification(s)` : 'View Notifications'}
                      aria-label="View Notifications"
                    >
                      <Bell className="w-4 h-4 max-[359px]:w-3.5 max-[359px]:h-3.5 sm:w-4 sm:h-4" />
                      {unreadNotificationsCount > 0 && (
                        <span
                          data-testid="navbar-notifications-badge"
                          className="absolute -top-1 -right-1 min-w-[16px] h-4 px-1 rounded-full bg-amber-500 text-black text-[9px] font-mono-numbers font-black flex items-center justify-center border border-[#0B0F19] shadow-sm animate-pulse"
                        >
                          {unreadNotificationsCount > 9 ? '9+' : unreadNotificationsCount}
                        </span>
                      )}
                    </button>

                    {showNotificationsMenu && (
                      <div
                        data-testid="navbar-notifications-dropdown"
                        className="fixed left-2 right-2 top-[56px] sm:absolute sm:left-auto sm:right-0 sm:top-full sm:mt-2 sm:w-96 max-w-[calc(100vw-16px)] rounded-2xl bg-[#0D1322] border border-[#2D3545] shadow-2xl z-[120] overflow-hidden"
                      >
                        <div className="px-3.5 py-2.5 bg-[#12192B] border-b border-[#222B3F] flex items-center justify-between gap-2">
                          <div className="flex items-center gap-2 min-w-0">
                            <Bell className="w-3.5 h-3.5 text-amber-400 shrink-0" />
                            <span className="text-xs font-black text-white truncate">Notifications</span>
                            {unreadNotificationsCount > 0 && (
                              <span className="px-1.5 py-0.5 rounded-full bg-amber-500/20 text-amber-300 border border-amber-500/30 text-[10px] font-bold shrink-0">
                                {unreadNotificationsCount} new
                              </span>
                            )}
                          </div>
                          {unreadNotificationsCount > 0 && markAllNotificationsAsRead && (
                            <button
                              type="button"
                              onClick={() => markAllNotificationsAsRead()}
                              className="text-[11px] font-bold text-amber-300 hover:text-amber-200 flex items-center gap-1 cursor-pointer shrink-0"
                            >
                              <CheckCheck className="w-3 h-3" />
                              Mark all read
                            </button>
                          )}
                        </div>

                        <div className="max-h-[320px] overflow-y-auto divide-y divide-[#1B2233]">
                          {userNotifications.length === 0 ? (
                            <div className="py-8 px-4 text-center">
                              <BellOff className="w-7 h-7 text-slate-600 mx-auto mb-2" />
                              <p className="text-xs font-bold text-slate-300">All caught up</p>
                              <p className="text-[11px] text-slate-500 mt-0.5">
                                Broadcasts, transaction alerts, and draw updates appear here.
                              </p>
                            </div>
                          ) : (
                            userNotifications.slice(0, 5).map((item: any) => {
                              const category = item.category || (item.type === 'deposit' ? 'deposit' : item.type === 'withdrawal' ? 'withdrawal' : item.type === 'ticket' || item.type === 'win' ? 'lottery' : 'system');
                              const isSpecial = category === 'special_broadcast';
                              const isNormal = category === 'normal_broadcast';
                              const badgeLabel = isSpecial
                                ? 'Special'
                                : isNormal
                                ? 'Notice'
                                : category === 'deposit'
                                ? 'Deposit'
                                : category === 'withdrawal'
                                ? 'Withdrawal'
                                : category === 'lottery'
                                ? 'Lottery'
                                : category === 'reward'
                                ? 'Reward'
                                : category === 'security'
                                ? 'Security'
                                : 'System';

                              const isUnread = !(item.is_read ?? item.isRead ?? false);
                              const threadId = item.thread_id ?? item.threadId ?? null;

                              return (
                                <button
                                  key={item.id}
                                  type="button"
                                  onClick={() => {
                                    if (isUnread && markNotificationAsRead) {
                                      markNotificationAsRead(item.id);
                                    }
                                    setShowNotificationsMenu(false);
                                    onOpenNotifications?.(isSpecial ? threadId : null);
                                  }}
                                  className={`w-full text-left px-3.5 py-2.5 flex items-start gap-2.5 hover:bg-[#151D31] transition-colors cursor-pointer ${
                                    isUnread ? 'bg-amber-500/[0.04]' : 'opacity-80'
                                  }`}
                                >
                                  <div className={`w-7 h-7 rounded-lg flex items-center justify-center shrink-0 mt-0.5 border ${
                                    isSpecial
                                      ? 'bg-fuchsia-500/15 border-fuchsia-500/35 text-fuchsia-300'
                                      : isNormal
                                      ? 'bg-sky-500/15 border-sky-500/35 text-sky-300'
                                      : category === 'deposit'
                                      ? 'bg-emerald-500/15 border-emerald-500/35 text-emerald-300'
                                      : category === 'withdrawal'
                                      ? 'bg-amber-500/15 border-amber-500/35 text-amber-300'
                                      : category === 'lottery'
                                      ? 'bg-violet-500/15 border-violet-500/35 text-violet-300'
                                      : category === 'security'
                                      ? 'bg-rose-500/15 border-rose-500/35 text-rose-300'
                                      : 'bg-slate-700/30 border-slate-600/40 text-slate-300'
                                  }`}>
                                    {isSpecial ? (
                                      <MessageSquare className="w-3.5 h-3.5" />
                                    ) : isNormal ? (
                                      <Megaphone className="w-3.5 h-3.5" />
                                    ) : category === 'deposit' ? (
                                      <ArrowDownLeft className="w-3.5 h-3.5" />
                                    ) : category === 'withdrawal' ? (
                                      <ArrowUpRight className="w-3.5 h-3.5" />
                                    ) : category === 'lottery' ? (
                                      <Ticket className="w-3.5 h-3.5" />
                                    ) : category === 'security' ? (
                                      <ShieldCheck className="w-3.5 h-3.5" />
                                    ) : (
                                      <Sparkles className="w-3.5 h-3.5" />
                                    )}
                                  </div>
                                  <div className="min-w-0 flex-1">
                                    <div className="flex items-center justify-between gap-2">
                                      <span className={`text-[10px] font-bold uppercase tracking-wider px-1.5 py-0.5 rounded ${
                                        isSpecial
                                          ? 'bg-fuchsia-500/20 text-fuchsia-300'
                                          : isNormal
                                          ? 'bg-sky-500/20 text-sky-300'
                                          : 'bg-white/5 text-slate-300'
                                      }`}>
                                        {badgeLabel}
                                      </span>
                                      {isUnread && (
                                        <span className="w-2 h-2 rounded-full bg-amber-400 shrink-0" />
                                      )}
                                    </div>
                                    <p className="text-xs font-bold text-white truncate mt-1">
                                      {item.title}
                                    </p>
                                    <p className="text-[11px] text-slate-400 line-clamp-2 break-words mt-0.5">
                                      {item.message}
                                    </p>
                                    {isSpecial && (
                                      <span className="inline-flex items-center gap-1 text-[10px] font-bold text-fuchsia-300 mt-1">
                                        <MessageSquare className="w-2.5 h-2.5" />
                                        Private 1-to-1 reply available
                                      </span>
                                    )}
                                  </div>
                                </button>
                              );
                            })
                          )}
                        </div>

                        <div className="p-2.5 bg-[#12192B] border-t border-[#222B3F]">
                          <button
                            type="button"
                            data-testid="navbar-open-notification-center"
                            onClick={() => {
                              setShowNotificationsMenu(false);
                              onOpenNotifications?.(null);
                            }}
                            className="w-full py-2 px-3 rounded-xl bg-gradient-to-r from-amber-500 to-yellow-400 hover:from-amber-400 hover:to-yellow-300 text-black font-black text-xs flex items-center justify-center gap-1.5 transition-all cursor-pointer"
                          >
                            <span>Open Notification Center</span>
                            <ExternalLink className="w-3.5 h-3.5" />
                          </button>
                        </div>
                      </div>
                    )}
                  </div>

                  {/* User Profile Pill: Desktop / Tablet sm+ ONLY */}
                  <button
                    onClick={() => {
                      if (onOpenProfile) onOpenProfile();
                      else handleNavClick('profile');
                    }}
                    className={`hidden sm:flex items-center gap-1.5 text-xs font-mono-numbers px-2.5 py-1.5 rounded-xl border transition-all cursor-pointer shrink-0 shadow-sm ${activeTab === 'profile'
                      ? 'bg-gradient-to-r from-[#ffd700] to-[#f5c451] text-[#0b0e14] border-[#fff2a3] font-bold'
                      : 'bg-[#151C2B] text-[#E1E2EB] border-[#2D3545] hover:border-[#F5C451]/50'
                      }`}
                    title="Open Player Profile"
                    aria-label="Open Player Profile"
                  >
                    <div className={`w-5 h-5 rounded-full flex items-center justify-center shrink-0 ${activeTab === 'profile' ? 'bg-[#0b0e14]/20 text-[#0b0e14]' : 'bg-[#05d5aa]/20 text-[#05d5aa]'
                      }`}>
                      <User className="w-3 h-3" />
                    </div>
                    <span className={`truncate max-w-[95px] lg:max-w-[120px] font-bold text-xs ${activeTab === 'profile' ? 'text-[#0b0e14]' : 'text-white'
                      }`}>
                      {usernameDisplay}
                    </span>
                    <ChevronDown className={`w-3 h-3 shrink-0 ${activeTab === 'profile' ? 'text-[#0b0e14]' : 'text-[#94A3B8]'
                      }`} />
                  </button>
                </>
              ) : (
                /* Login / Sign Up Button when unauthenticated */
                <button
                  onClick={() => setIsAuthModalOpen(true)}
                  className="btn-gold px-2.5 max-[359px]:px-2 xs:px-3 sm:px-4.5 py-1.5 max-[359px]:py-1 sm:py-2 rounded-xl max-[359px]:rounded-lg text-xs max-[359px]:text-[11px] sm:text-sm font-bold flex items-center gap-1 sm:gap-1.5 shadow-md cursor-pointer whitespace-nowrap shrink-0"
                >
                  <LogIn className="w-3.5 h-3.5 max-[359px]:w-3 max-[359px]:h-3 sm:w-4 sm:h-4" />
                  <span>Login</span>
                </button>
              )}

            </div>

          </div>
        </div>
      </header>

      {/* ======================================================== */}
      {/* 2. REFINED BOTTOM MOBILE NAV BAR (< 768px, Hidden in Active Room) */}
      {/* Four items: 1. Home, 2. Wallet, 3. Promotion, 4. Profile */}
      {/* ======================================================== */}
      {!isInGameRoom && (
        <nav
          className="md:hidden fixed bottom-0 left-0 right-0 z-40 bg-[#0B0F19]/95 backdrop-blur-xl border-t border-[rgba(245,196,81,0.18)] px-1 xs:px-2 py-1 safe-area-pb shadow-[0_-5px_25px_rgba(0,0,0,0.85)]"
          aria-label="Mobile Bottom Navigation"
        >
          <div className="grid grid-cols-4 max-w-md mx-auto items-center">

            {/* 1. Home */}
            <button
              onClick={() => {
                if (onGoHome) onGoHome();
                else handleNavClick('lotteries');
              }}
              className={`min-h-[46px] flex flex-col items-center justify-center py-1 rounded-xl transition-all cursor-pointer ${activeTab === 'lotteries' ? 'text-[#ffd700]' : 'text-[#94A3B8] hover:text-[#E1E2EB]'
                }`}
            >
              <div className={`p-1.5 rounded-lg transition-colors ${activeTab === 'lotteries' ? 'bg-amber-500/15 text-[#ffd700]' : ''}`}>
                <Flame className="w-4.5 h-4.5 xs:w-5 xs:h-5" />
              </div>
              <span className={`text-[10px] xs:text-[11px] tracking-tight mt-0.5 leading-none ${activeTab === 'lotteries' ? 'font-bold text-[#ffd700]' : 'font-medium'}`}>
                Home
              </span>
            </button>

            {/* 2. Virtual Wallet */}
            <button
              onClick={() => handleNavClick('wallet')}
              className={`min-h-[46px] flex flex-col items-center justify-center py-1 rounded-xl transition-all cursor-pointer ${activeTab === 'wallet' ? 'text-[#ffd700]' : 'text-[#94A3B8] hover:text-[#E1E2EB]'
                }`}
            >
              <div className={`p-1.5 rounded-lg transition-colors ${activeTab === 'wallet' ? 'bg-amber-500/15 text-[#ffd700]' : ''}`}>
                <Wallet className="w-4.5 h-4.5 xs:w-5 xs:h-5" />
              </div>
              <span className={`text-[10px] xs:text-[11px] tracking-tight mt-0.5 leading-none ${activeTab === 'wallet' ? 'font-bold text-[#ffd700]' : 'font-medium'}`}>
                Wallet
              </span>
            </button>

            {/* 3. Promotion */}
            <button
              onClick={() => handleNavClick('promotion')}
              className={`min-h-[46px] flex flex-col items-center justify-center py-1 rounded-xl transition-all cursor-pointer ${activeTab === 'promotion' ? 'text-[#ffd700]' : 'text-[#94A3B8] hover:text-[#E1E2EB]'
                }`}
            >
              <div className={`p-1.5 rounded-lg transition-colors ${activeTab === 'promotion' ? 'bg-amber-500/15 text-[#ffd700]' : ''}`}>
                <Gift className="w-4.5 h-4.5 xs:w-5 xs:h-5" />
              </div>
              <span className={`text-[10px] xs:text-[11px] tracking-tight mt-0.5 leading-none ${activeTab === 'promotion' ? 'font-bold text-[#ffd700]' : 'font-medium'}`}>
                Promotion
              </span>
            </button>

            {/* 4. Player Profile */}
            <button
              onClick={() => {
                if (onOpenProfile) onOpenProfile();
                else handleNavClick('profile');
              }}
              className={`min-h-[46px] flex flex-col items-center justify-center py-1 rounded-xl transition-all cursor-pointer ${activeTab === 'profile' ? 'text-[#ffd700]' : 'text-[#94A3B8] hover:text-[#E1E2EB]'
                }`}
            >
              <div className={`p-1.5 rounded-lg transition-colors ${activeTab === 'profile' ? 'bg-amber-500/15 text-[#ffd700]' : ''}`}>
                <User className="w-4.5 h-4.5 xs:w-5 xs:h-5" />
              </div>
              <span className={`text-[10px] xs:text-[11px] tracking-tight mt-0.5 leading-none ${activeTab === 'profile' ? 'font-bold text-[#ffd700]' : 'font-medium'}`}>
                Profile
              </span>
            </button>

          </div>
        </nav>
      )}
    </>
  );
}
