import React, { useState, useMemo, useEffect } from 'react';
import {
  Bell,
  X,
  CheckCheck,
  Sparkles,
  Gift,
  Rocket,
  Ticket,
  ShieldCheck,
  Clock,
  Trash2,
  AlertTriangle,
  RefreshCw,
  ExternalLink,
  BellOff,
  Megaphone,
  MessageSquare,
  Send,
  ArrowDownLeft,
  ArrowUpRight,
  ChevronLeft,
  Lock,
  PlayCircle,
  Camera,
  Share2,
  Link2
} from 'lucide-react';
import { useLottery } from '../context/LotteryContext';
import { BroadcastMessageEntry } from '../types/admin';
import { getSupportedPlatformLabel, validateBroadcastLink } from '../utils/broadcastLinks';

interface NotificationsModalProps {
  isOpen: boolean;
  onClose: () => void;
  onNavigate?: (tab: string) => void;
  initialThreadId?: string | null;
}

export default function NotificationsModal({
  isOpen,
  onClose,
  onNavigate,
  initialThreadId = null
}: NotificationsModalProps) {
  const {
    userNotifications = [],
    unreadNotificationsCount = 0,
    loadingNotifications,
    fetchUserNotifications,
    markNotificationAsRead,
    markAllNotificationsAsRead,
    clearUserNotifications,
    getBroadcastThreadDetail,
    replyToSpecialBroadcast
  } = useLottery() as any;

  const [activeFilter, setActiveFilter] = useState('all');
  const [showClearConfirm, setShowClearConfirm] = useState(false);
  const [isClearing, setIsClearing] = useState(false);

  // Active detail state for Normal Notice or Special 1-to-1 Thread
  const [selectedNotice, setSelectedNotice] = useState<any | null>(null);
  const [activeThreadId, setActiveThreadId] = useState<string | null>(initialThreadId);
  const [threadDetail, setThreadDetail] = useState<{
    thread: any;
    broadcast: any;
    messages: BroadcastMessageEntry[];
  } | null>(null);
  const [loadingThread, setLoadingThread] = useState(false);
  const [replyBody, setReplyBody] = useState('');
  const [sendingReply, setSendingReply] = useState(false);
  const [replyError, setReplyError] = useState<string | null>(null);

  useEffect(() => {
    if (isOpen && initialThreadId) {
      openSpecialThread(initialThreadId);
    }
    if (!isOpen) {
      setSelectedNotice(null);
      setActiveThreadId(null);
      setThreadDetail(null);
      setReplyBody('');
      setReplyError(null);
    }
  }, [isOpen, initialThreadId]);

  const openSpecialThread = async (threadId: string) => {
    if (!threadId || !getBroadcastThreadDetail) return;
    setSelectedNotice(null);
    setActiveThreadId(threadId);
    setLoadingThread(true);
    setReplyError(null);
    try {
      const res = await getBroadcastThreadDetail(threadId);
      if (res?.success) {
        setThreadDetail({
          thread: res.thread,
          broadcast: res.broadcast,
          messages: Array.isArray(res.messages) ? res.messages : []
        });
      } else {
        setReplyError(res?.error || 'Could not load private conversation.');
      }
    } finally {
      setLoadingThread(false);
    }
  };

  const handleSendUserReply = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!activeThreadId || !replyBody.trim() || !replyToSpecialBroadcast) return;
    setSendingReply(true);
    setReplyError(null);
    try {
      const res = await replyToSpecialBroadcast(activeThreadId, replyBody.trim());
      if (!res?.success) {
        setReplyError(res?.error || 'Failed to send reply.');
        return;
      }
      setReplyBody('');
      const refreshed = await getBroadcastThreadDetail(activeThreadId);
      if (refreshed?.success) {
        setThreadDetail({
          thread: refreshed.thread,
          broadcast: refreshed.broadcast,
          messages: Array.isArray(refreshed.messages) ? refreshed.messages : []
        });
      }
    } finally {
      setSendingReply(false);
    }
  };

  const resolveCategory = (n: any): string => {
    if (n?.category) return String(n.category);
    if (n?.type === 'lottery') return 'lottery';
    if (n?.type === 'reward' || n?.type === 'bonus') return 'reward';
    if (n?.type === 'security') return 'security';
    return 'system';
  };

  // Filtered notifications
  const filteredNotifications = useMemo(() => {
    if (!Array.isArray(userNotifications)) return [];
    return userNotifications.filter((item) => {
      const cat = resolveCategory(item);
      if (activeFilter === 'unread') return !item.is_read || Number(item.thread_unread_count || 0) > 0;
      if (activeFilter === 'normal_broadcast') return cat === 'normal_broadcast';
      if (activeFilter === 'special_broadcast') return cat === 'special_broadcast';
      if (activeFilter === 'lottery') return cat === 'lottery' || item.type === 'lottery' || item.type === 'game';
      if (activeFilter === 'transactions') return cat === 'deposit' || cat === 'withdrawal';
      if (activeFilter === 'reward') return cat === 'reward' || cat === 'security' || item.type === 'reward' || item.type === 'bonus' || item.type === 'security';
      return true;
    });
  }, [userNotifications, activeFilter]);

  if (!isOpen) return null;

  const handleNotificationClick = (item: any) => {
    const cat = resolveCategory(item);
    if (!item.is_read && markNotificationAsRead) {
      markNotificationAsRead(item.id);
    }

    if (cat === 'special_broadcast' && item.thread_id) {
      openSpecialThread(item.thread_id);
      return;
    }

    if (cat === 'normal_broadcast') {
      setSelectedNotice(item);
      setActiveThreadId(null);
      return;
    }

    if (item.action_url) {
      const url = String(item.action_url);
      if (url.includes('wallet') && onNavigate) {
        onNavigate('wallet');
        if (onClose) onClose();
      } else if (url.startsWith('results:') && onNavigate) {
        onNavigate('results');
        if (onClose) onClose();
      } else if ((url.includes('lottery') || url.startsWith('lottery:')) && onNavigate) {
        onNavigate('lotteries');
        if (onClose) onClose();
      }
    }
  };

  const handleConfirmClear = async () => {
    setIsClearing(true);
    try {
      if (clearUserNotifications) {
        await clearUserNotifications();
      }
      setShowClearConfirm(false);
    } finally {
      setIsClearing(false);
    }
  };

  const formatTimestamp = (dateStr?: string) => {
    if (!dateStr) return 'Just now';
    try {
      const date = new Date(dateStr);
      const now = new Date();
      const diffMs = now.getTime() - date.getTime();
      const diffMins = Math.floor(diffMs / 60000);
      const diffHours = Math.floor(diffMs / 3600000);
      const diffDays = Math.floor(diffMs / 86400000);

      if (diffMins < 1) return 'Just now';
      if (diffMins < 60) return `${diffMins}m ago`;
      if (diffHours < 24) return `${diffHours}h ago`;
      if (diffDays < 7) return `${diffDays}d ago`;

      return date.toLocaleDateString('en-US', {
        month: 'short',
        day: 'numeric',
        hour: '2-digit',
        minute: '2-digit'
      });
    } catch {
      return 'Recently';
    }
  };

  const renderLinkBadge = (platform?: string | null, rawUrl?: string | null) => {
    if (!rawUrl) return null;
    const checked = validateBroadcastLink(rawUrl, (platform as any) || undefined);
    if (!checked.valid || !checked.cleanUrl) return null;
    const icon =
      checked.platform === 'youtube' ? (
        <PlayCircle className="w-3.5 h-3.5 text-rose-400 shrink-0" />
      ) : checked.platform === 'instagram' ? (
        <Camera className="w-3.5 h-3.5 text-pink-400 shrink-0" />
      ) : checked.platform === 'facebook' ? (
        <Share2 className="w-3.5 h-3.5 text-blue-400 shrink-0" />
      ) : (
        <Link2 className="w-3.5 h-3.5 text-purple-300 shrink-0" />
      );

    return (
      <a
        href={checked.cleanUrl}
        target="_blank"
        rel="noopener noreferrer"
        onClick={(e) => e.stopPropagation()}
        className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-purple-500/15 hover:bg-purple-500/25 border border-purple-500/35 text-xs font-bold text-purple-200 transition-colors max-w-full"
      >
        {icon}
        <span className="truncate">Open {getSupportedPlatformLabel(checked.platform)} Link</span>
        <ExternalLink className="w-3 h-3 shrink-0" />
      </a>
    );
  };

  const getNotificationIcon = (item: any) => {
    const cat = resolveCategory(item);
    switch (cat) {
      case 'normal_broadcast':
        return <Megaphone className="w-5 h-5 text-amber-400" />;
      case 'special_broadcast':
        return <Sparkles className="w-5 h-5 text-purple-300" />;
      case 'deposit':
        return <ArrowDownLeft className="w-5 h-5 text-emerald-400" />;
      case 'withdrawal':
        return <ArrowUpRight className="w-5 h-5 text-cyan-400" />;
      case 'lottery':
        return <Ticket className="w-5 h-5 text-purple-400" />;
      case 'reward':
        return <Gift className="w-5 h-5 text-amber-400" />;
      case 'security':
        return <ShieldCheck className="w-5 h-5 text-blue-400" />;
      default:
        if (item?.type === 'game') return <Rocket className="w-5 h-5 text-emerald-400" />;
        return <Bell className="w-5 h-5 text-amber-400" />;
    }
  };

  const getCategoryTag = (item: any) => {
    const cat = resolveCategory(item);
    if (cat === 'normal_broadcast') {
      return {
        label: 'Announcement',
        cls: 'bg-amber-500/15 text-amber-300 border-amber-500/30'
      };
    }
    if (cat === 'special_broadcast') {
      return {
        label: 'Special Interactive',
        cls: 'bg-purple-500/20 text-purple-200 border-purple-500/40'
      };
    }
    if (cat === 'deposit') {
      return {
        label: 'Deposit',
        cls: 'bg-emerald-500/15 text-emerald-300 border-emerald-500/30'
      };
    }
    if (cat === 'withdrawal') {
      return {
        label: 'Withdrawal',
        cls: 'bg-cyan-500/15 text-cyan-300 border-cyan-500/30'
      };
    }
    if (cat === 'lottery') {
      return {
        label: 'Lottery Event',
        cls: 'bg-indigo-500/15 text-indigo-300 border-indigo-500/30'
      };
    }
    if (cat === 'reward') {
      return {
        label: 'Reward',
        cls: 'bg-amber-500/15 text-amber-300 border-amber-500/30'
      };
    }
    if (cat === 'security') {
      return {
        label: 'Security Alert',
        cls: 'bg-rose-500/15 text-rose-300 border-rose-500/30'
      };
    }
    return {
      label: 'System',
      cls: 'bg-white/5 text-[#94A3B8] border-white/10'
    };
  };

  return (
    <div
      data-testid="notifications-center-modal"
      className="fixed inset-0 z-50 bg-[#07090E] text-white flex flex-col overflow-hidden animate-in fade-in duration-200"
    >
      {/* Top Banner Accent Line */}
      <div className="h-1 w-full bg-gradient-to-r from-amber-500 via-yellow-400 to-purple-500 shrink-0" />

      {/* Main Full-Screen Header */}
      <header className="border-b border-[#1F2737] bg-[#0B0F19]/90 backdrop-blur-xl px-3 sm:px-6 lg:px-8 py-3 sm:py-4 shrink-0">
        <div className="max-w-6xl mx-auto flex items-center justify-between gap-2.5 min-w-0">
          {/* Title & Bell Badge */}
          <div className="flex items-center gap-2.5 sm:gap-3 min-w-0">
            <div className="w-9 h-9 rounded-xl bg-amber-500/10 border border-amber-500/30 flex items-center justify-center text-amber-400 shrink-0">
              <Bell className="w-5 h-5" />
            </div>
            <div className="min-w-0">
              <div className="flex items-center gap-2 min-w-0">
                <h1 className="font-display font-black text-base sm:text-xl text-white truncate">
                  Notifications & Alerts
                </h1>
                {unreadNotificationsCount > 0 && (
                  <span className="px-2 py-0.5 rounded-full bg-amber-500 text-black text-[10px] sm:text-xs font-mono-numbers font-black shrink-0">
                    {unreadNotificationsCount} New
                  </span>
                )}
              </div>
              <p className="text-[11px] sm:text-xs text-[#94A3B8] hidden sm:block truncate">
                Announcements, private admin chats, lottery lifecycle updates, and deposit/withdrawal alerts
              </p>
            </div>
          </div>

          {/* Header Action Buttons */}
          <div className="flex items-center gap-1.5 sm:gap-2 shrink-0">
            {unreadNotificationsCount > 0 && !activeThreadId && !selectedNotice && (
              <button
                type="button"
                onClick={markAllNotificationsAsRead}
                className="px-2.5 sm:px-3 py-2 rounded-xl bg-amber-500/10 hover:bg-amber-500/20 text-amber-300 border border-amber-500/30 text-xs font-bold flex items-center gap-1.5 transition-all cursor-pointer shadow-sm min-h-[38px]"
                title="Mark all notifications as read"
              >
                <CheckCheck className="w-4 h-4 shrink-0" />
                <span className="hidden sm:inline">Mark All Read</span>
              </button>
            )}

            {userNotifications.length > 0 && !activeThreadId && !selectedNotice && (
              <button
                type="button"
                onClick={() => setShowClearConfirm(true)}
                className="px-2.5 sm:px-3 py-2 rounded-xl bg-white/5 hover:bg-rose-500/15 text-[#94A3B8] hover:text-rose-400 border border-[#272A31] hover:border-rose-500/30 text-xs font-bold flex items-center gap-1.5 transition-all cursor-pointer shadow-sm min-h-[38px]"
                title="Clear all notifications"
              >
                <Trash2 className="w-4 h-4 shrink-0" />
                <span className="hidden md:inline">Clear All</span>
              </button>
            )}

            <button
              type="button"
              onClick={onClose}
              className="w-9 h-9 rounded-xl bg-[#151C2B] hover:bg-[#1E2638] text-[#94A3B8] hover:text-white flex items-center justify-center border border-[#272A31] transition-colors cursor-pointer shrink-0"
              title="Close notifications"
              aria-label="Close notifications"
            >
              <X className="w-5 h-5" />
            </button>
          </div>
        </div>
      </header>

      {/* Main Content Area */}
      <main className="flex-1 overflow-y-auto px-3 sm:px-6 lg:px-8 py-4 sm:py-6">
        <div className="max-w-4xl mx-auto space-y-4 min-w-0">
          {/* DETAIL VIEW A: NORMAL BROADCAST ANNOUNCEMENT (NO REPLY ALLOWED) */}
          {selectedNotice ? (
            <div
              data-testid="normal-broadcast-detail"
              className="rounded-2xl bg-[#0E131F] border border-amber-500/35 p-4 sm:p-6 space-y-4 animate-in fade-in duration-150"
            >
              <div className="flex items-center justify-between gap-2 pb-3 border-b border-[#1F2737]">
                <button
                  type="button"
                  onClick={() => setSelectedNotice(null)}
                  className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-[#151C2B] hover:bg-[#1E2638] border border-[#272A31] text-xs font-bold text-white cursor-pointer"
                >
                  <ChevronLeft className="w-4 h-4" />
                  <span>All Notifications</span>
                </button>
                <span className="px-2.5 py-0.5 rounded-full bg-amber-500/15 text-amber-300 border border-amber-500/30 text-[10px] font-bold uppercase">
                  Normal Announcement
                </span>
              </div>

              <div className="space-y-2">
                <div className="flex items-center justify-between gap-2 flex-wrap">
                  <h2 className="font-display font-black text-base sm:text-xl text-white break-words">
                    {selectedNotice.title}
                  </h2>
                  <span className="text-[11px] font-mono-numbers text-[#64748B]">
                    {selectedNotice.created_at ? new Date(selectedNotice.created_at).toLocaleString() : 'Just now'}
                  </span>
                </div>
                <div className="p-4 rounded-xl bg-[#07090E] border border-[#1F2737] text-xs sm:text-sm text-[#CBD5E1] leading-relaxed whitespace-pre-wrap break-words">
                  {selectedNotice.message}
                </div>
                <p className="text-[11px] text-[#64748B] flex items-center gap-1.5 pt-1">
                  <Megaphone className="w-3.5 h-3.5 text-amber-400/70 shrink-0" />
                  <span>One-way announcement — replies are disabled for Normal Messages.</span>
                </p>
              </div>
            </div>
          ) : activeThreadId ? (
            /* DETAIL VIEW B: SPECIAL MESSAGE PRIVATE 1-TO-1 CONVERSATION */
            <div
              data-testid="special-broadcast-conversation"
              className="rounded-2xl bg-[#0E131F] border border-purple-500/40 overflow-hidden flex flex-col animate-in fade-in duration-150"
            >
              <div className="p-3.5 sm:p-5 border-b border-[#1F2737] bg-[#131126] space-y-2.5">
                <div className="flex items-center justify-between gap-2 flex-wrap">
                  <button
                    type="button"
                    onClick={() => {
                      setActiveThreadId(null);
                      setThreadDetail(null);
                    }}
                    className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-[#151C2B] hover:bg-[#1E2638] border border-[#272A31] text-xs font-bold text-white cursor-pointer"
                  >
                    <ChevronLeft className="w-4 h-4" />
                    <span>All Notifications</span>
                  </button>

                  <span className="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full bg-purple-500/20 text-purple-200 border border-purple-500/40 text-[10px] font-bold uppercase">
                    <Lock className="w-3 h-3" />
                    Private 1-to-1 Conversation
                  </span>
                </div>

                {threadDetail?.broadcast && (
                  <div className="space-y-2">
                    <h2 className="font-display font-black text-base sm:text-lg text-white break-words">
                      {threadDetail.broadcast.title}
                    </h2>
                    {renderLinkBadge(threadDetail.broadcast.link_platform, threadDetail.broadcast.link_url)}
                  </div>
                )}
              </div>

              {/* Conversation History */}
              <div className="p-3.5 sm:p-5 space-y-3 max-h-[55vh] overflow-y-auto bg-[#07090E]">
                {loadingThread ? (
                  <div className="py-12 text-center text-xs text-[#94A3B8]">
                    <RefreshCw className="w-6 h-6 text-purple-400 animate-spin mx-auto mb-2" />
                    Loading private messages...
                  </div>
                ) : threadDetail?.messages && threadDetail.messages.length > 0 ? (
                  threadDetail.messages.map((msg) => {
                    const isUser = msg.sender_role === 'user';
                    return (
                      <div key={msg.id} className={`flex flex-col ${isUser ? 'items-end' : 'items-start'}`}>
                        <div
                          className={`max-w-[88%] sm:max-w-[78%] rounded-2xl px-3.5 py-2.5 text-xs sm:text-sm leading-relaxed break-words whitespace-pre-wrap ${
                            isUser
                              ? 'bg-purple-500/20 border border-purple-400/40 text-white'
                              : 'bg-[#131B2A] border border-amber-500/30 text-[#E2E8F0]'
                          }`}
                        >
                          <div className="flex items-center justify-between gap-3 mb-1 text-[10px] font-bold">
                            <span className={isUser ? 'text-purple-300' : 'text-amber-300'}>
                              {isUser ? 'You (Private)' : 'EarnFlow Admin'}
                            </span>
                            <span className="text-[#64748B] font-mono-numbers">
                              {new Date(msg.created_at).toLocaleString()}
                            </span>
                          </div>
                          {msg.body}
                        </div>
                      </div>
                    );
                  })
                ) : (
                  <div className="py-8 text-center text-xs text-[#64748B]">No messages found in this thread.</div>
                )}
              </div>

              {replyError && (
                <div className="px-4 py-2 bg-rose-500/15 border-t border-rose-500/30 text-xs text-rose-300">
                  {replyError}
                </div>
              )}

              {/* User Private Reply Form */}
              <form
                onSubmit={handleSendUserReply}
                className="p-3.5 sm:p-4 border-t border-[#1F2737] bg-[#0B0F19] flex flex-col sm:flex-row items-stretch sm:items-end gap-2.5"
              >
                <div className="flex-1 min-w-0">
                  <textarea
                    data-testid="special-reply-input"
                    rows={2}
                    maxLength={2000}
                    value={replyBody}
                    onChange={(e) => setReplyBody(e.target.value)}
                    placeholder="Write a private reply to EarnFlow Admin (never visible to other players)..."
                    className="w-full min-w-0 bg-[#07090E] border border-[#272A31] focus:border-purple-400 rounded-xl px-3 py-2 text-xs sm:text-sm text-white outline-none resize-none"
                  />
                  <div className="text-[10px] text-[#64748B] mt-1 font-mono-numbers flex justify-between">
                    <span>Only you and authorized admins can view this thread.</span>
                    <span>{replyBody.length}/2000</span>
                  </div>
                </div>
                <button
                  type="submit"
                  data-testid="special-reply-submit"
                  disabled={sendingReply || !replyBody.trim()}
                  className="btn-gold px-4 py-2.5 rounded-xl text-xs font-black flex items-center justify-center gap-1.5 cursor-pointer disabled:opacity-50 min-h-[42px] shrink-0"
                >
                  <Send className="w-3.5 h-3.5 text-black" />
                  <span>{sendingReply ? 'Sending...' : 'Send Reply'}</span>
                </button>
              </form>
            </div>
          ) : (
            /* MAIN INBOX LIST */
            <>
              {/* Filter Pills Bar */}
              <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar pb-1">
                {[
                  { id: 'all', label: `All (${userNotifications.length})` },
                  { id: 'unread', label: `Unread (${unreadNotificationsCount})` },
                  { id: 'special_broadcast', label: 'Special Chats' },
                  { id: 'normal_broadcast', label: 'Announcements' },
                  { id: 'lottery', label: 'Lotteries' },
                  { id: 'transactions', label: 'Deposits & Withdrawals' },
                  { id: 'reward', label: 'Rewards & Security' }
                ].map((f) => (
                  <button
                    key={f.id}
                    type="button"
                    onClick={() => setActiveFilter(f.id)}
                    className={`px-3 py-1.5 rounded-xl text-xs font-bold transition-all cursor-pointer shrink-0 min-h-[34px] ${
                      activeFilter === f.id
                        ? 'bg-amber-400 text-black shadow-md font-black'
                        : 'bg-[#151C2B] text-[#94A3B8] hover:text-white border border-[#272A31]'
                    }`}
                  >
                    {f.label}
                  </button>
                ))}

                <button
                  type="button"
                  onClick={() => fetchUserNotifications && fetchUserNotifications()}
                  disabled={loadingNotifications}
                  className="ml-auto w-8 h-8 rounded-xl bg-[#151C2B] hover:bg-[#1E2638] text-[#94A3B8] hover:text-amber-300 border border-[#272A31] flex items-center justify-center transition-colors cursor-pointer shrink-0"
                  title="Refresh notifications"
                  aria-label="Refresh notifications"
                >
                  <RefreshCw className={`w-3.5 h-3.5 ${loadingNotifications ? 'animate-spin text-amber-400' : ''}`} />
                </button>
              </div>

              {/* Notifications Card List */}
              {loadingNotifications && userNotifications.length === 0 ? (
                <div className="py-20 text-center space-y-3">
                  <RefreshCw className="w-8 h-8 text-amber-400 animate-spin mx-auto" />
                  <p className="text-xs text-[#94A3B8]">Loading synchronized notifications...</p>
                </div>
              ) : filteredNotifications.length > 0 ? (
                <div className="space-y-3">
                  {filteredNotifications.map((n: any) => {
                    const isSpecial = resolveCategory(n) === 'special_broadcast';
                    const isNormalBroadcast = resolveCategory(n) === 'normal_broadcast';
                    const hasThreadUnread = Number(n.thread_unread_count || 0) > 0;
                    const isUnread = !n.is_read || hasThreadUnread;
                    const tag = getCategoryTag(n);

                    return (
                      <div
                        key={n.id}
                        onClick={() => handleNotificationClick(n)}
                        className={`group relative rounded-2xl p-4 sm:p-5 transition-all duration-200 cursor-pointer border min-w-0 ${
                          isSpecial
                            ? isUnread
                              ? 'bg-[#15122b] border-purple-500/55 hover:border-purple-400 shadow-[0_0_18px_rgba(168,85,247,0.14)]'
                              : 'bg-[#101020] border-purple-500/25 hover:border-purple-400/50'
                            : isUnread
                              ? 'bg-[#131B2A] border-amber-500/40 hover:border-amber-400 shadow-[0_0_15px_rgba(245,196,81,0.08)]'
                              : 'bg-[#0E131F] border-[#1F2737] hover:border-[#2D384D] hover:bg-[#121826]'
                        }`}
                      >
                        <div className="flex items-start gap-3 sm:gap-4 min-w-0">
                          <div
                            className={`w-10 h-10 sm:w-11 sm:h-11 rounded-2xl flex items-center justify-center shrink-0 mt-0.5 shadow-inner border ${
                              isSpecial
                                ? 'bg-[#0B0F19] border-purple-500/45 text-purple-300'
                                : isUnread
                                  ? 'bg-[#0B0F19] border-amber-500/40 text-amber-400'
                                  : 'bg-[#0B0F19] border-[#272A31] text-[#94A3B8]'
                            }`}
                          >
                            {getNotificationIcon(n)}
                          </div>

                          <div className="flex-1 min-w-0 space-y-1.5">
                            <div className="flex items-start justify-between gap-2 flex-wrap">
                              <div className="flex items-center gap-2 flex-wrap min-w-0">
                                <span className={`px-2 py-0.5 rounded-full text-[10px] font-bold uppercase border ${tag.cls}`}>
                                  {tag.label}
                                </span>
                                {isUnread && <span className="w-2 h-2 rounded-full bg-amber-400 shrink-0" />}
                                {hasThreadUnread && (
                                  <span className="px-2 py-0.5 rounded-full bg-purple-500 text-white text-[10px] font-black">
                                    {n.thread_unread_count} New Reply
                                  </span>
                                )}
                              </div>

                              <span className="text-[11px] font-mono-numbers text-[#64748B] flex items-center gap-1 shrink-0 whitespace-nowrap">
                                <Clock className="w-3 h-3 text-[#64748B]" />
                                {formatTimestamp(n.created_at)}
                              </span>
                            </div>

                            <h3
                              className={`font-display font-bold text-sm sm:text-base leading-snug break-words ${
                                isUnread ? 'text-white' : 'text-[#E2E8F0]'
                              }`}
                            >
                              {n.title}
                            </h3>

                            <p className="text-xs sm:text-sm text-[#94A3B8] leading-relaxed break-words whitespace-pre-wrap">
                              {n.message}
                            </p>

                            {isSpecial && renderLinkBadge(n.link_platform, n.link_url)}

                            <div className="pt-1 flex flex-wrap items-center gap-3">
                              {isSpecial && n.thread_id && (
                                <span className="inline-flex items-center gap-1.5 text-xs font-bold text-purple-300 group-hover:underline">
                                  <MessageSquare className="w-3.5 h-3.5" />
                                  <span>Open Conversation & Reply</span>
                                </span>
                              )}

                              {!isSpecial && !isNormalBroadcast && n.action_url && (
                                <span className="inline-flex items-center gap-1 text-xs font-bold text-amber-400 group-hover:underline">
                                  <span>Open details</span>
                                  <ExternalLink className="w-3 h-3" />
                                </span>
                              )}

                              {n.reference_id && !isSpecial && !isNormalBroadcast && (
                                <span className="text-[10px] font-mono-numbers text-[#64748B] bg-white/5 px-2 py-0.5 rounded-md">
                                  Ref: {n.reference_id}
                                </span>
                              )}

                              {!n.is_read && (
                                <button
                                  type="button"
                                  onClick={(e) => {
                                    e.stopPropagation();
                                    markNotificationAsRead(n.id);
                                  }}
                                  className="text-[11px] font-medium text-[#64748B] hover:text-amber-300 transition-colors cursor-pointer"
                                >
                                  Mark as read
                                </button>
                              )}
                            </div>
                          </div>
                        </div>
                      </div>
                    );
                  })}
                </div>
              ) : (
                <div className="rounded-3xl bg-[#0E131F] border border-[#1F2737] p-8 sm:p-12 text-center space-y-4 my-8">
                  <div className="w-16 h-16 rounded-3xl bg-amber-500/10 border border-amber-500/20 flex items-center justify-center text-amber-400/60 mx-auto">
                    <BellOff className="w-8 h-8" />
                  </div>
                  <div className="space-y-1">
                    <h3 className="font-display font-black text-lg text-white">No Notifications Found</h3>
                    <p className="text-xs sm:text-sm text-[#94A3B8] max-w-md mx-auto">
                      {activeFilter === 'unread'
                        ? "You've read all your notifications! Check back later for announcements and updates."
                        : "You're all caught up! Broadcasts, lottery updates, deposits, and withdrawal alerts will appear here."}
                    </p>
                  </div>

                  {activeFilter !== 'all' && (
                    <button
                      type="button"
                      onClick={() => setActiveFilter('all')}
                      className="px-4 py-2 rounded-xl btn-gold text-xs font-bold cursor-pointer"
                    >
                      View All Notifications
                    </button>
                  )}
                </div>
              )}
            </>
          )}
        </div>
      </main>

      {/* Confirmation Modal for Clear All */}
      {showClearConfirm && (
        <div className="fixed inset-0 z-60 flex items-center justify-center p-4 bg-black/80 backdrop-blur-sm animate-in fade-in duration-150">
          <div className="w-full max-w-md rounded-2xl bg-[#0B0F19] border border-[#272A31] p-6 space-y-4 shadow-2xl text-left">
            <div className="flex items-center gap-3">
              <div className="w-10 h-10 rounded-xl bg-rose-500/15 border border-rose-500/30 flex items-center justify-center text-rose-400 shrink-0">
                <AlertTriangle className="w-5 h-5" />
              </div>
              <div>
                <h3 className="font-display font-black text-base text-white">Clear All Notifications?</h3>
                <p className="text-xs text-[#94A3B8]">
                  This will remove all current alerts from your inbox view.
                </p>
              </div>
            </div>

            <div className="flex items-center justify-end gap-2.5 pt-2">
              <button
                type="button"
                onClick={() => setShowClearConfirm(false)}
                disabled={isClearing}
                className="px-4 py-2 rounded-xl bg-[#151C2B] hover:bg-[#1E2638] text-xs font-bold text-[#94A3B8] hover:text-white border border-[#272A31] transition-colors cursor-pointer"
              >
                Cancel
              </button>
              <button
                type="button"
                onClick={handleConfirmClear}
                disabled={isClearing}
                className="px-4 py-2 rounded-xl bg-rose-600 hover:bg-rose-500 text-xs font-bold text-white transition-all flex items-center gap-1.5 cursor-pointer shadow-lg shadow-rose-600/30"
              >
                {isClearing ? (
                  <>
                    <RefreshCw className="w-3.5 h-3.5 animate-spin" />
                    <span>Clearing...</span>
                  </>
                ) : (
                  <>
                    <Trash2 className="w-3.5 h-3.5" />
                    <span>Confirm Clear</span>
                  </>
                )}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
