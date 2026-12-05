import React, { useEffect, useMemo, useState } from 'react';
import {
  Bell,
  Calendar,
  CheckCheck,
  CheckCircle2,
  ChevronLeft,
  Clock,
  Edit3,
  ExternalLink,
  Eye,
  Filter,
  Inbox,
  Link2,
  Lock,
  Megaphone,
  MessageSquare,
  RefreshCw,
  Search,
  Send,
  ShieldAlert,
  Sparkles,
  Trash2,
  User,
  Users,
  PlayCircle,
  Camera,
  Share2,
  X
} from 'lucide-react';
import { useLottery } from '../../../src/context/LotteryContext';
import {
  BroadcastMessageEntry,
  BroadcastMessageType,
  BroadcastRecord,
  BroadcastThreadSummary
} from '../../../src/types/admin';
import {
  getSupportedPlatformLabel,
  SupportedLinkPlatform,
  validateBroadcastLink
} from '../../../src/utils/broadcastLinks';

function renderPlatformIcon(platform: SupportedLinkPlatform | string | null | undefined) {
  if (platform === 'youtube') return <PlayCircle className="w-3.5 h-3.5 text-rose-400 shrink-0" />;
  if (platform === 'instagram') return <Camera className="w-3.5 h-3.5 text-pink-400 shrink-0" />;
  if (platform === 'facebook') return <Share2 className="w-3.5 h-3.5 text-blue-400 shrink-0" />;
  return <Link2 className="w-3.5 h-3.5 text-amber-400 shrink-0" />;
}

export default function NotificationBroadcastCenter() {
  const {
    showToast,
    adminGetBroadcasts,
    adminSaveBroadcast,
    adminSendBroadcast,
    adminDeleteBroadcast,
    adminGetBroadcastThreads,
    adminGetThreadMessages,
    adminReplyBroadcastThread
  } = useLottery() as any;

  const [subView, setSubView] = useState<'compose' | 'history' | 'conversations'>('compose');
  const [broadcasts, setBroadcasts] = useState<BroadcastRecord[]>([]);
  const [loading, setLoading] = useState(true);
  const [submitting, setSubmitting] = useState(false);

  // Composer state
  const [editingBroadcastId, setEditingBroadcastId] = useState<string | null>(null);
  const [messageType, setMessageType] = useState<BroadcastMessageType>('normal');
  const [title, setTitle] = useState('');
  const [content, setContent] = useState('');
  const [linkPlatform, setLinkPlatform] = useState<SupportedLinkPlatform | ''>('');
  const [linkUrl, setLinkUrl] = useState('');
  const [scheduleEnabled, setScheduleEnabled] = useState(false);
  const [scheduledForLocal, setScheduledForLocal] = useState('');
  const [showMobilePreview, setShowMobilePreview] = useState(false);
  const [confirmSendModal, setConfirmSendModal] = useState<{ mode: 'new' | 'existing'; broadcastId?: string } | null>(null);

  // History filter state
  const [historyFilter, setHistoryFilter] = useState<'all' | 'sent' | 'scheduled' | 'draft' | 'special'>('all');
  const [historySearch, setHistorySearch] = useState('');

  // Special Message Private Conversations state
  const [selectedBroadcast, setSelectedBroadcast] = useState<BroadcastRecord | null>(null);
  const [threads, setThreads] = useState<BroadcastThreadSummary[]>([]);
  const [loadingThreads, setLoadingThreads] = useState(false);
  const [threadSearch, setThreadSearch] = useState('');
  const [activeThread, setActiveThread] = useState<BroadcastThreadSummary | null>(null);
  const [threadMessages, setThreadMessages] = useState<BroadcastMessageEntry[]>([]);
  const [loadingMessages, setLoadingMessages] = useState(false);
  const [replyText, setReplyText] = useState('');
  const [sendingReply, setSendingReply] = useState(false);

  const linkValidation = useMemo(() => {
    if (messageType !== 'special') {
      return { valid: true, hasLink: false, platform: null, cleanUrl: null };
    }
    return validateBroadcastLink(linkUrl, linkPlatform || undefined);
  }, [messageType, linkUrl, linkPlatform]);

  const loadBroadcasts = async () => {
    if (!adminGetBroadcasts) return;
    setLoading(true);
    try {
      const res = await adminGetBroadcasts();
      if (res?.success && Array.isArray(res.broadcasts)) {
        setBroadcasts(res.broadcasts);
      }
    } catch (err: any) {
      showToast?.('Failed to load broadcasts: ' + (err?.message || err), 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadBroadcasts();
  }, []);

  const resetComposer = () => {
    setEditingBroadcastId(null);
    setMessageType('normal');
    setTitle('');
    setContent('');
    setLinkPlatform('');
    setLinkUrl('');
    setScheduleEnabled(false);
    setScheduledForLocal('');
  };

  const handleSelectEdit = (b: BroadcastRecord) => {
    if (b.status === 'sent' || b.status === 'sending') return;
    setEditingBroadcastId(b.id);
    setMessageType(b.message_type);
    setTitle(b.title);
    setContent(b.content);
    setLinkPlatform(b.link_platform || '');
    setLinkUrl(b.link_url || '');
    if (b.status === 'scheduled' && b.scheduled_for) {
      setScheduleEnabled(true);
      try {
        const d = new Date(b.scheduled_for);
        const pad = (n: number) => String(n).padStart(2, '0');
        setScheduledForLocal(
          `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`
        );
      } catch {
        setScheduledForLocal('');
      }
    } else {
      setScheduleEnabled(false);
      setScheduledForLocal('');
    }
    setSubView('compose');
  };

  const handleLinkUrlChange = (val: string) => {
    setLinkUrl(val);
    const trimmed = val.trim();
    if (trimmed) {
      const autoCheck = validateBroadcastLink(trimmed);
      if (autoCheck.valid && autoCheck.platform && !linkPlatform) {
        setLinkPlatform(autoCheck.platform);
      }
    }
  };

  const validateForm = (action: 'draft' | 'schedule' | 'send_now'): string | null => {
    if (!title.trim()) return 'Message title is required.';
    if (title.trim().length > 160) return 'Message title must be 160 characters or fewer.';
    if (!content.trim()) return 'Message content is required.';
    if (content.trim().length > 4000) return 'Message content must be 4000 characters or fewer.';
    if (messageType === 'special' && (linkUrl.trim() || linkPlatform)) {
      if (!linkValidation.valid) {
        return linkValidation.error || 'Unsupported or unsafe link.';
      }
    }
    if (action === 'schedule') {
      if (!scheduledForLocal) return 'Select a date and time to schedule delivery.';
      const targetMs = new Date(scheduledForLocal).getTime();
      if (!Number.isFinite(targetMs) || targetMs <= Date.now() + 30_000) {
        return 'Scheduled delivery time must be at least 30 seconds in the future.';
      }
    }
    return null;
  };

  const handleSaveOrSend = async (action: 'draft' | 'schedule' | 'send_now') => {
    const errMsg = validateForm(action);
    if (errMsg) {
      showToast?.(errMsg, 'error');
      return;
    }

    if (action === 'send_now' && !confirmSendModal) {
      setConfirmSendModal({ mode: 'new' });
      return;
    }

    setSubmitting(true);
    try {
      const payload: Record<string, any> = {
        id: editingBroadcastId || undefined,
        message_type: messageType,
        title: title.trim(),
        content: content.trim(),
        action
      };
      if (messageType === 'special' && linkValidation.hasLink && linkValidation.cleanUrl) {
        payload.link_url = linkValidation.cleanUrl;
        payload.link_platform = linkValidation.platform;
      }
      if (action === 'schedule') {
        payload.scheduled_for = new Date(scheduledForLocal).toISOString();
      }

      const res = await adminSaveBroadcast(payload);
      if (!res?.success) {
        showToast?.(res?.error || 'Failed to process broadcast.', 'error');
        return;
      }

      if (action === 'send_now') {
        showToast?.(
          `Broadcast sent to ${res.total_recipients ?? res.newly_delivered ?? 0} registered user(s)!`,
          'success'
        );
      } else if (action === 'schedule') {
        showToast?.('Broadcast scheduled safely for future delivery.', 'success');
      } else {
        showToast?.('Broadcast saved as draft.', 'success');
      }

      setConfirmSendModal(null);
      resetComposer();
      await loadBroadcasts();
      setSubView('history');
    } catch (err: any) {
      showToast?.(err?.message || 'Broadcast request failed.', 'error');
    } finally {
      setSubmitting(false);
    }
  };

  const handleSendExisting = async (broadcastId: string) => {
    setSubmitting(true);
    try {
      const res = await adminSendBroadcast(broadcastId);
      if (!res?.success) {
        showToast?.(res?.error || 'Failed to deliver broadcast.', 'error');
        return;
      }
      showToast?.(`Broadcast delivered to ${res.total_recipients ?? 0} user(s)!`, 'success');
      setConfirmSendModal(null);
      await loadBroadcasts();
    } catch (err: any) {
      showToast?.(err?.message || 'Delivery failed.', 'error');
    } finally {
      setSubmitting(false);
    }
  };

  const handleDeleteBroadcast = async (b: BroadcastRecord) => {
    if (!window.confirm(`Delete "${b.title}" permanently? Any associated inbox items will also be removed.`)) {
      return;
    }
    try {
      const res = await adminDeleteBroadcast(b.id);
      if (!res?.success) {
        showToast?.(res?.error || 'Delete failed.', 'error');
        return;
      }
      showToast?.('Broadcast deleted.', 'info');
      if (selectedBroadcast?.id === b.id) {
        setSelectedBroadcast(null);
        setActiveThread(null);
        setSubView('history');
      }
      await loadBroadcasts();
    } catch (err: any) {
      showToast?.(err?.message || 'Delete failed.', 'error');
    }
  };

  const openBroadcastConversations = async (b: BroadcastRecord) => {
    setSelectedBroadcast(b);
    setActiveThread(null);
    setThreadMessages([]);
    setSubView('conversations');
    setLoadingThreads(true);
    try {
      const res = await adminGetBroadcastThreads(b.id);
      if (res?.success && Array.isArray(res.threads)) {
        setThreads(res.threads);
      } else {
        setThreads([]);
      }
    } catch (err: any) {
      showToast?.(err?.message || 'Failed to load conversations.', 'error');
    } finally {
      setLoadingThreads(false);
    }
  };

  const openThreadDetail = async (t: BroadcastThreadSummary) => {
    setActiveThread(t);
    setLoadingMessages(true);
    try {
      const res = await adminGetThreadMessages(t.id);
      if (res?.success && Array.isArray(res.messages)) {
        setThreadMessages(res.messages);
        setThreads(prev => prev.map(row => (row.id === t.id ? { ...row, admin_unread_count: 0 } : row)));
        await loadBroadcasts();
      }
    } catch (err: any) {
      showToast?.(err?.message || 'Failed to load messages.', 'error');
    } finally {
      setLoadingMessages(false);
    }
  };

  const handleAdminSendReply = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!activeThread || !replyText.trim()) return;
    setSendingReply(true);
    try {
      const body = replyText.trim();
      const res = await adminReplyBroadcastThread(activeThread.id, body);
      if (!res?.success) {
        showToast?.(res?.error || 'Failed to send reply.', 'error');
        return;
      }
      setReplyText('');
      const refreshed = await adminGetThreadMessages(activeThread.id);
      if (refreshed?.success && Array.isArray(refreshed.messages)) {
        setThreadMessages(refreshed.messages);
      }
      if (selectedBroadcast) {
        const tRes = await adminGetBroadcastThreads(selectedBroadcast.id);
        if (tRes?.success && Array.isArray(tRes.threads)) setThreads(tRes.threads);
      }
      await loadBroadcasts();
    } catch (err: any) {
      showToast?.(err?.message || 'Reply error.', 'error');
    } finally {
      setSendingReply(false);
    }
  };

  const summary = useMemo(() => {
    return {
      total: broadcasts.length,
      sent: broadcasts.filter(b => b.status === 'sent').length,
      pending: broadcasts.filter(b => b.status === 'draft' || b.status === 'scheduled').length,
      unreadReplies: broadcasts.reduce((acc, b) => acc + Number(b.unread_reply_count || 0), 0)
    };
  }, [broadcasts]);

  const filteredBroadcasts = useMemo(() => {
    const q = historySearch.trim().toLowerCase();
    return broadcasts.filter(b => {
      if (historyFilter === 'sent' && b.status !== 'sent') return false;
      if (historyFilter === 'scheduled' && b.status !== 'scheduled') return false;
      if (historyFilter === 'draft' && b.status !== 'draft') return false;
      if (historyFilter === 'special' && b.message_type !== 'special') return false;
      if (q) {
        return (
          b.title.toLowerCase().includes(q) ||
          b.content.toLowerCase().includes(q) ||
          (b.link_platform || '').toLowerCase().includes(q)
        );
      }
      return true;
    });
  }, [broadcasts, historyFilter, historySearch]);

  const filteredThreads = useMemo(() => {
    const q = threadSearch.trim().toLowerCase();
    if (!q) return threads;
    return threads.filter(
      t =>
        (t.username || '').toLowerCase().includes(q) ||
        (t.email || '').toLowerCase().includes(q) ||
        (t.last_message_preview || '').toLowerCase().includes(q)
    );
  }, [threads, threadSearch]);

  return (
    <div data-testid="admin-broadcast-center" className="space-y-5 min-w-0">
      {/* KPI Header Bar */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <div className="bg-[#0d1117] border border-[#272a31] rounded-2xl p-3.5 sm:p-4">
          <div className="flex items-center justify-between text-[11px] text-[#8b92a2] uppercase font-bold">
            <span>Total Broadcasts</span>
            <Megaphone className="w-4 h-4 text-amber-400 shrink-0" />
          </div>
          <div className="text-xl font-mono-numbers font-black text-white mt-1">{summary.total}</div>
        </div>
        <div className="bg-[#0d1117] border border-[#272a31] rounded-2xl p-3.5 sm:p-4">
          <div className="flex items-center justify-between text-[11px] text-[#8b92a2] uppercase font-bold">
            <span>Sent Campaigns</span>
            <CheckCheck className="w-4 h-4 text-emerald-400 shrink-0" />
          </div>
          <div className="text-xl font-mono-numbers font-black text-emerald-400 mt-1">{summary.sent}</div>
        </div>
        <div className="bg-[#0d1117] border border-[#272a31] rounded-2xl p-3.5 sm:p-4">
          <div className="flex items-center justify-between text-[11px] text-[#8b92a2] uppercase font-bold">
            <span>Draft / Scheduled</span>
            <Clock className="w-4 h-4 text-cyan-400 shrink-0" />
          </div>
          <div className="text-xl font-mono-numbers font-black text-cyan-400 mt-1">{summary.pending}</div>
        </div>
        <div className="bg-[#0d1117] border border-[#272a31] rounded-2xl p-3.5 sm:p-4">
          <div className="flex items-center justify-between text-[11px] text-[#8b92a2] uppercase font-bold">
            <span>Unread User Replies</span>
            <MessageSquare className="w-4 h-4 text-purple-400 shrink-0" />
          </div>
          <div className="text-xl font-mono-numbers font-black text-purple-300 mt-1">{summary.unreadReplies}</div>
        </div>
      </div>

      {/* Sub-navigation Toolbar */}
      <div className="flex flex-wrap items-center justify-between gap-2 bg-[#0d1117] border border-[#272a31] rounded-2xl p-2.5 sm:p-3">
        <div className="flex flex-wrap items-center gap-1.5 min-w-0">
          <button
            type="button"
            data-testid="broadcast-tab-compose"
            onClick={() => setSubView('compose')}
            className={`px-3.5 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5 transition-all cursor-pointer min-h-[38px] ${
              subView === 'compose'
                ? 'bg-gradient-to-r from-amber-400 to-amber-500 text-black font-black shadow-md'
                : 'bg-[#141924] text-[#9ba3b4] hover:text-white border border-[#272a31]'
            }`}
          >
            <Send className="w-3.5 h-3.5 shrink-0" />
            <span>{editingBroadcastId ? 'Edit Broadcast' : 'Create New Message'}</span>
          </button>

          <button
            type="button"
            data-testid="broadcast-tab-history"
            onClick={() => {
              setSubView('history');
              loadBroadcasts();
            }}
            className={`px-3.5 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5 transition-all cursor-pointer min-h-[38px] ${
              subView === 'history'
                ? 'bg-gradient-to-r from-amber-400 to-amber-500 text-black font-black shadow-md'
                : 'bg-[#141924] text-[#9ba3b4] hover:text-white border border-[#272a31]'
            }`}
          >
            <Inbox className="w-3.5 h-3.5 shrink-0" />
            <span>Message History ({broadcasts.length})</span>
          </button>

          {selectedBroadcast && (
            <button
              type="button"
              data-testid="broadcast-tab-conversations"
              onClick={() => setSubView('conversations')}
              className={`px-3.5 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5 transition-all cursor-pointer min-h-[38px] ${
                subView === 'conversations'
                  ? 'bg-purple-500 text-white font-black shadow-md'
                  : 'bg-purple-500/15 text-purple-300 border border-purple-500/30 hover:bg-purple-500/25'
              }`}
            >
              <MessageSquare className="w-3.5 h-3.5 shrink-0" />
              <span className="truncate max-w-[160px]">Replies: {selectedBroadcast.title}</span>
            </button>
          )}
        </div>

        <button
          type="button"
          onClick={loadBroadcasts}
          disabled={loading}
          className="px-3 py-2 rounded-xl bg-[#141924] hover:bg-[#1b2232] border border-[#272a31] text-xs font-bold text-[#9ba3b4] hover:text-white flex items-center gap-1.5 cursor-pointer min-h-[38px]"
        >
          <RefreshCw className={`w-3.5 h-3.5 ${loading ? 'animate-spin text-amber-400' : ''}`} />
          <span>Refresh</span>
        </button>
      </div>

      {/* VIEW 1: COMPOSE + LIVE PREVIEW */}
      {subView === 'compose' && (
        <div className="grid grid-cols-1 lg:grid-cols-12 gap-4 sm:gap-5 items-start">
          {/* Editor Column */}
          <div className="lg:col-span-7 bg-[#0d1117] border border-[#272a31] rounded-2xl p-4 sm:p-6 space-y-4 min-w-0">
            <div className="flex items-center justify-between gap-2 pb-3 border-b border-[#1f2737]">
              <div className="min-w-0">
                <h3 className="font-display font-black text-base text-white truncate">
                  {editingBroadcastId ? 'Edit Draft / Scheduled Broadcast' : 'Create Platform Broadcast'}
                </h3>
                <p className="text-xs text-[#8b92a2]">
                  Delivered securely to all active registered users in batch chunks.
                </p>
              </div>
              {editingBroadcastId && (
                <button
                  type="button"
                  onClick={resetComposer}
                  className="text-xs text-amber-400 hover:underline font-bold cursor-pointer shrink-0"
                >
                  Cancel Edit
                </button>
              )}
            </div>

            {/* Message Type Selector */}
            <div className="space-y-2">
              <label className="text-xs font-bold text-[#cbd5e1] block">Message Type</label>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                <button
                  type="button"
                  data-testid="select-type-normal"
                  onClick={() => {
                    setMessageType('normal');
                    setLinkPlatform('');
                    setLinkUrl('');
                  }}
                  className={`p-3.5 rounded-xl border text-left transition-all cursor-pointer ${
                    messageType === 'normal'
                      ? 'bg-amber-500/15 border-amber-400 text-white shadow-sm'
                      : 'bg-[#07090d] border-[#272a31] text-[#8b92a2] hover:border-[#3c4250]'
                  }`}
                >
                  <div className="flex items-center gap-2 font-bold text-xs text-amber-300">
                    <Megaphone className="w-4 h-4 shrink-0" />
                    <span>Normal Message</span>
                  </div>
                  <p className="text-[11px] text-[#94a3b8] mt-1">
                    One-way announcement for rules, maintenance, or platform news. No replies.
                  </p>
                </button>

                <button
                  type="button"
                  data-testid="select-type-special"
                  onClick={() => setMessageType('special')}
                  className={`p-3.5 rounded-xl border text-left transition-all cursor-pointer ${
                    messageType === 'special'
                      ? 'bg-purple-500/15 border-purple-400 text-white shadow-sm'
                      : 'bg-[#07090d] border-[#272a31] text-[#8b92a2] hover:border-[#3c4250]'
                  }`}
                >
                  <div className="flex items-center gap-2 font-bold text-xs text-purple-300">
                    <Sparkles className="w-4 h-4 shrink-0" />
                    <span>Special Message</span>
                  </div>
                  <p className="text-[11px] text-[#94a3b8] mt-1">
                    Private 1-to-1 user replies + optional YouTube, Instagram, or Facebook link.
                  </p>
                </button>
              </div>
            </div>

            {/* Title */}
            <div className="space-y-1.5">
              <div className="flex items-center justify-between">
                <label className="text-xs font-bold text-[#cbd5e1]">Message Title</label>
                <span className="text-[10px] font-mono-numbers text-[#64748b]">{title.length}/160</span>
              </div>
              <input
                type="text"
                data-testid="broadcast-title-input"
                maxLength={160}
                value={title}
                onChange={(e) => setTitle(e.target.value)}
                placeholder={
                  messageType === 'special'
                    ? 'e.g., VIP Community Event — Watch & Reply Directly'
                    : 'e.g., Scheduled Wallet Maintenance Notice'
                }
                className="w-full min-w-0 bg-[#07090d] border border-[#272a31] focus:border-amber-400 rounded-xl px-3.5 py-2.5 text-sm text-white outline-none"
              />
            </div>

            {/* Content */}
            <div className="space-y-1.5">
              <div className="flex items-center justify-between">
                <label className="text-xs font-bold text-[#cbd5e1]">Message Content</label>
                <span className="text-[10px] font-mono-numbers text-[#64748b]">{content.length}/4000</span>
              </div>
              <textarea
                data-testid="broadcast-content-input"
                rows={5}
                maxLength={4000}
                value={content}
                onChange={(e) => setContent(e.target.value)}
                placeholder="Write a clear, accurate announcement or special message for all EarnFlow.in players..."
                className="w-full min-w-0 bg-[#07090d] border border-[#272a31] focus:border-amber-400 rounded-xl px-3.5 py-2.5 text-sm text-white outline-none resize-y"
              />
            </div>

            {/* Special Message Optional Supported Link */}
            {messageType === 'special' && (
              <div className="p-4 rounded-xl bg-[#07090d] border border-purple-500/30 space-y-3">
                <div className="flex items-center justify-between gap-2 flex-wrap">
                  <div className="flex items-center gap-2">
                    <Link2 className="w-4 h-4 text-purple-400 shrink-0" />
                    <span className="text-xs font-bold text-white">Optional Supported Link (Allowlist Only)</span>
                  </div>
                  <span className="text-[10px] px-2 py-0.5 rounded-full bg-purple-500/15 text-purple-300 border border-purple-500/30 font-semibold">
                    YouTube · Instagram · Facebook
                  </span>
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
                  <select
                    data-testid="broadcast-link-platform"
                    value={linkPlatform}
                    onChange={(e) => setLinkPlatform(e.target.value as any)}
                    className="bg-[#0d1117] border border-[#272a31] focus:border-purple-400 rounded-xl px-3 py-2 text-xs text-white outline-none min-h-[40px]"
                  >
                    <option value="">Auto-detect / No Link</option>
                    <option value="youtube">YouTube</option>
                    <option value="instagram">Instagram</option>
                    <option value="facebook">Facebook</option>
                  </select>

                  <input
                    type="url"
                    data-testid="broadcast-link-url"
                    value={linkUrl}
                    onChange={(e) => handleLinkUrlChange(e.target.value)}
                    placeholder="https://www.youtube.com/watch?v=..."
                    className="sm:col-span-2 w-full min-w-0 bg-[#0d1117] border border-[#272a31] focus:border-purple-400 rounded-xl px-3 py-2 text-xs text-white outline-none min-h-[40px]"
                  />
                </div>

                {(linkUrl.trim() || linkPlatform) && (
                  <div
                    className={`text-[11px] px-3 py-2 rounded-lg flex items-start gap-2 ${
                      linkValidation.valid
                        ? 'bg-emerald-500/10 border border-emerald-500/30 text-emerald-300'
                        : 'bg-rose-500/10 border border-rose-500/30 text-rose-300'
                    }`}
                  >
                    {linkValidation.valid ? (
                      <>
                        <CheckCircle2 className="w-3.5 h-3.5 shrink-0 mt-0.5" />
                        <span className="break-all">
                          Verified {getSupportedPlatformLabel(linkValidation.platform)} HTTPS link ready.
                        </span>
                      </>
                    ) : (
                      <>
                        <ShieldAlert className="w-3.5 h-3.5 shrink-0 mt-0.5" />
                        <span>{linkValidation.error}</span>
                      </>
                    )}
                  </div>
                )}
              </div>
            )}

            {/* Schedule Option */}
            <div className="p-3.5 rounded-xl bg-[#07090d] border border-[#272a31] space-y-2.5">
              <label className="flex items-center gap-2 text-xs font-bold text-[#cbd5e1] cursor-pointer">
                <input
                  type="checkbox"
                  checked={scheduleEnabled}
                  onChange={(e) => setScheduleEnabled(e.target.checked)}
                  className="accent-amber-400 w-4 h-4 rounded"
                />
                <Calendar className="w-3.5 h-3.5 text-cyan-400" />
                <span>Schedule future delivery (processed automatically by server lifecycle tick)</span>
              </label>

              {scheduleEnabled && (
                <input
                  type="datetime-local"
                  value={scheduledForLocal}
                  onChange={(e) => setScheduledForLocal(e.target.value)}
                  className="w-full sm:w-auto bg-[#0d1117] border border-cyan-500/40 rounded-xl px-3 py-2 text-xs text-white outline-none"
                />
              )}
            </div>

            {/* Action Buttons */}
            <div className="flex flex-wrap items-center justify-between gap-2.5 pt-2 border-t border-[#1f2737]">
              <button
                type="button"
                onClick={() => setShowMobilePreview((p) => !p)}
                className="lg:hidden px-3.5 py-2.5 rounded-xl bg-[#141924] border border-[#272a31] text-xs font-bold text-amber-300 flex items-center gap-1.5 cursor-pointer"
              >
                <Eye className="w-3.5 h-3.5" />
                <span>{showMobilePreview ? 'Hide Preview' : 'Preview Before Sending'}</span>
              </button>

              <div className="flex flex-wrap items-center gap-2 ml-auto">
                <button
                  type="button"
                  data-testid="broadcast-save-draft-btn"
                  disabled={submitting}
                  onClick={() => handleSaveOrSend('draft')}
                  className="px-4 py-2.5 rounded-xl bg-[#141924] hover:bg-[#1b2232] border border-[#272a31] text-xs font-bold text-white cursor-pointer min-h-[40px]"
                >
                  Save Draft
                </button>

                {scheduleEnabled && (
                  <button
                    type="button"
                    data-testid="broadcast-schedule-btn"
                    disabled={submitting}
                    onClick={() => handleSaveOrSend('schedule')}
                    className="px-4 py-2.5 rounded-xl bg-cyan-500/15 hover:bg-cyan-500/25 border border-cyan-500/40 text-xs font-bold text-cyan-300 flex items-center gap-1.5 cursor-pointer min-h-[40px]"
                  >
                    <Clock className="w-3.5 h-3.5" />
                    <span>Schedule Broadcast</span>
                  </button>
                )}

                <button
                  type="button"
                  data-testid="broadcast-send-now-btn"
                  disabled={submitting}
                  onClick={() => handleSaveOrSend('send_now')}
                  className="btn-gold px-4 py-2.5 rounded-xl text-xs font-black flex items-center gap-1.5 cursor-pointer shadow-lg shadow-amber-500/20 min-h-[40px]"
                >
                  <Send className="w-3.5 h-3.5 text-black" />
                  <span>Send to All Users</span>
                </button>
              </div>
            </div>
          </div>

          {/* Preview Column */}
          <div
            className={`lg:col-span-5 bg-[#0d1117] border border-[#272a31] rounded-2xl p-4 sm:p-6 space-y-4 min-w-0 ${
              showMobilePreview ? 'block' : 'hidden lg:block'
            }`}
          >
            <div className="flex items-center justify-between pb-3 border-b border-[#1f2737]">
              <div className="flex items-center gap-2">
                <Eye className="w-4 h-4 text-amber-400" />
                <h4 className="font-display font-bold text-sm text-white">Live User Inbox Preview</h4>
              </div>
              <span className="text-[10px] font-mono-numbers px-2 py-0.5 rounded bg-white/5 text-[#8b92a2] uppercase">
                {messageType === 'special' ? 'Special Interactive' : 'Normal Announcement'}
              </span>
            </div>

            <div
              className={`rounded-2xl p-4 sm:p-5 border space-y-3 ${
                messageType === 'special'
                  ? 'bg-[#131126] border-purple-500/40'
                  : 'bg-[#131B2A] border-amber-500/40'
              }`}
            >
              <div className="flex items-start gap-3">
                <div
                  className={`w-10 h-10 rounded-xl flex items-center justify-center shrink-0 border ${
                    messageType === 'special'
                      ? 'bg-purple-500/15 border-purple-500/40 text-purple-300'
                      : 'bg-amber-500/15 border-amber-500/40 text-amber-400'
                  }`}
                >
                  {messageType === 'special' ? <Sparkles className="w-5 h-5" /> : <Megaphone className="w-5 h-5" />}
                </div>
                <div className="min-w-0 flex-1 space-y-1">
                  <div className="flex items-center gap-2 flex-wrap">
                    <span
                      className={`text-[10px] font-bold uppercase px-2 py-0.5 rounded-full ${
                        messageType === 'special'
                          ? 'bg-purple-500/20 text-purple-300 border border-purple-500/30'
                          : 'bg-amber-500/20 text-amber-300 border border-amber-500/30'
                      }`}
                    >
                      {messageType === 'special' ? 'Special Message' : 'Announcement'}
                    </span>
                    <span className="text-[10px] text-[#64748b] font-mono-numbers">Just now</span>
                  </div>
                  <h5 className="font-display font-bold text-sm text-white break-words">
                    {title.trim() || 'Broadcast title preview'}
                  </h5>
                  <p className="text-xs text-[#94A3B8] whitespace-pre-wrap break-words leading-relaxed">
                    {content.trim() || 'Your formatted announcement or interactive special message body will render here.'}
                  </p>
                </div>
              </div>

              {messageType === 'special' && linkValidation.valid && linkValidation.hasLink && linkValidation.cleanUrl && (
                <a
                  href={linkValidation.cleanUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="flex items-center justify-between gap-2 px-3 py-2 rounded-xl bg-black/40 border border-purple-500/30 text-xs text-purple-200 hover:border-purple-400 transition-colors"
                >
                  <span className="flex items-center gap-2 min-w-0">
                    {renderPlatformIcon(linkValidation.platform)}
                    <span className="font-bold shrink-0">
                      Open on {getSupportedPlatformLabel(linkValidation.platform)}
                    </span>
                  </span>
                  <ExternalLink className="w-3.5 h-3.5 shrink-0 text-purple-300" />
                </a>
              )}

              <div className="pt-2 border-t border-white/10 flex items-center justify-between text-[11px]">
                {messageType === 'special' ? (
                  <span className="text-purple-300 font-bold flex items-center gap-1.5">
                    <Lock className="w-3 h-3" />
                    Private 1-to-1 Reply Thread Enabled
                  </span>
                ) : (
                  <span className="text-[#64748b]">Read-only platform announcement</span>
                )}
              </div>
            </div>
          </div>
        </div>
      )}

      {/* VIEW 2: BROADCAST HISTORY */}
      {subView === 'history' && (
        <div className="space-y-4">
          <div className="bg-[#0d1117] border border-[#272a31] rounded-2xl p-3 sm:p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
            <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar pb-1 sm:pb-0">
              {([
                { id: 'all', label: 'All' },
                { id: 'sent', label: 'Sent' },
                { id: 'scheduled', label: 'Scheduled' },
                { id: 'draft', label: 'Drafts' },
                { id: 'special', label: 'Special Chats' }
              ] as const).map((f) => (
                <button
                  key={f.id}
                  type="button"
                  onClick={() => setHistoryFilter(f.id)}
                  className={`px-3 py-1.5 rounded-xl text-xs font-bold shrink-0 cursor-pointer transition-colors ${
                    historyFilter === f.id
                      ? 'bg-amber-400 text-black font-black'
                      : 'bg-[#141924] text-[#8b92a2] hover:text-white border border-[#272a31]'
                  }`}
                >
                  {f.label}
                </button>
              ))}
            </div>

            <div className="relative w-full sm:w-64 min-w-0">
              <Search className="w-3.5 h-3.5 text-[#8b92a2] absolute left-3 top-1/2 -translate-y-1/2" />
              <input
                type="text"
                value={historySearch}
                onChange={(e) => setHistorySearch(e.target.value)}
                placeholder="Search title or content..."
                className="w-full min-w-0 bg-[#07090d] border border-[#272a31] focus:border-amber-400 rounded-xl pl-8 pr-3 py-2 text-xs text-white outline-none"
              />
            </div>
          </div>

          {filteredBroadcasts.length === 0 ? (
            <div className="bg-[#0d1117] border border-[#272a31] rounded-2xl p-8 text-center space-y-3">
              <Bell className="w-8 h-8 text-amber-400/50 mx-auto" />
              <h4 className="font-display font-bold text-white text-sm">No Broadcast Messages Yet</h4>
              <p className="text-xs text-[#8b92a2] max-w-md mx-auto">
                Create a Normal Announcement or an interactive Special Message to reach all EarnFlow.in players.
              </p>
            </div>
          ) : (
            <div className="space-y-3">
              {filteredBroadcasts.map((b) => (
                <div
                  key={b.id}
                  className="bg-[#0d1117] border border-[#272a31] rounded-2xl p-4 sm:p-5 space-y-3 min-w-0"
                >
                  <div className="flex flex-col sm:flex-row sm:items-start justify-between gap-2.5">
                    <div className="space-y-1.5 min-w-0">
                      <div className="flex items-center gap-2 flex-wrap">
                        <span
                          className={`px-2 py-0.5 rounded-full text-[10px] font-bold uppercase ${
                            b.message_type === 'special'
                              ? 'bg-purple-500/20 text-purple-300 border border-purple-500/30'
                              : 'bg-amber-500/20 text-amber-300 border border-amber-500/30'
                          }`}
                        >
                          {b.message_type === 'special' ? 'Special Message' : 'Normal Message'}
                        </span>
                        <span
                          className={`px-2 py-0.5 rounded-full text-[10px] font-mono-numbers font-bold uppercase ${
                            b.status === 'sent'
                              ? 'bg-emerald-500/15 text-emerald-400 border border-emerald-500/30'
                              : b.status === 'scheduled'
                                ? 'bg-cyan-500/15 text-cyan-300 border border-cyan-500/30'
                                : 'bg-white/5 text-[#94a3b8] border border-white/10'
                          }`}
                        >
                          {b.status}
                        </span>
                        {b.link_platform && (
                          <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-white/5 border border-white/10 text-[10px] text-white font-semibold">
                            {renderPlatformIcon(b.link_platform)}
                            {getSupportedPlatformLabel(b.link_platform)}
                          </span>
                        )}
                      </div>
                      <h4 className="font-display font-bold text-white text-sm sm:text-base break-words">
                        {b.title}
                      </h4>
                    </div>

                    <span className="text-[11px] font-mono-numbers text-[#64748b] shrink-0">
                      {b.sent_at
                        ? `Sent ${new Date(b.sent_at).toLocaleString()}`
                        : b.scheduled_for
                          ? `Scheduled ${new Date(b.scheduled_for).toLocaleString()}`
                          : `Updated ${new Date(b.updated_at).toLocaleString()}`}
                    </span>
                  </div>

                  <p className="text-xs text-[#94A3B8] whitespace-pre-wrap break-words leading-relaxed">
                    {b.content}
                  </p>

                  {/* Metrics + Actions */}
                  <div className="pt-3 border-t border-[#1f2737] flex flex-wrap items-center justify-between gap-2.5">
                    <div className="flex flex-wrap items-center gap-3 text-[11px] font-mono-numbers text-[#8b92a2]">
                      <span className="flex items-center gap-1">
                        <Users className="w-3.5 h-3.5 text-amber-400" />
                        Delivered: <strong className="text-white">{b.delivered_count}</strong>
                      </span>
                      <span>
                        Read: <strong className="text-emerald-400">{b.read_count}</strong>
                      </span>
                      {b.message_type === 'special' && (
                        <>
                          <span>
                            Replies: <strong className="text-purple-300">{b.reply_count}</strong>
                          </span>
                          {b.unread_reply_count > 0 && (
                            <span className="px-2 py-0.5 rounded-full bg-purple-500 text-white font-black text-[10px]">
                              {b.unread_reply_count} Unread Reply
                            </span>
                          )}
                        </>
                      )}
                    </div>

                    <div className="flex flex-wrap items-center gap-2">
                      {(b.status === 'draft' || b.status === 'scheduled') && (
                        <>
                          <button
                            type="button"
                            onClick={() => handleSelectEdit(b)}
                            className="px-3 py-1.5 rounded-xl bg-[#141924] hover:bg-[#1b2232] border border-[#272a31] text-xs font-bold text-white flex items-center gap-1 cursor-pointer"
                          >
                            <Edit3 className="w-3.5 h-3.5" />
                            <span>Edit</span>
                          </button>
                          <button
                            type="button"
                            onClick={() => setConfirmSendModal({ mode: 'existing', broadcastId: b.id })}
                            className="btn-gold px-3 py-1.5 rounded-xl text-xs font-black flex items-center gap-1 cursor-pointer"
                          >
                            <Send className="w-3.5 h-3.5 text-black" />
                            <span>Send Now</span>
                          </button>
                        </>
                      )}

                      {b.message_type === 'special' && b.status === 'sent' && (
                        <button
                          type="button"
                          onClick={() => openBroadcastConversations(b)}
                          className="px-3 py-1.5 rounded-xl bg-purple-500/20 hover:bg-purple-500/30 border border-purple-500/40 text-xs font-bold text-purple-200 flex items-center gap-1.5 cursor-pointer"
                        >
                          <MessageSquare className="w-3.5 h-3.5" />
                          <span>Manage Replies ({b.thread_count})</span>
                        </button>
                      )}

                      <button
                        type="button"
                        onClick={() => handleDeleteBroadcast(b)}
                        className="px-2.5 py-1.5 rounded-xl bg-rose-500/10 hover:bg-rose-500/20 border border-rose-500/30 text-xs font-bold text-rose-400 flex items-center gap-1 cursor-pointer"
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                        <span className="hidden sm:inline">Delete</span>
                      </button>
                    </div>
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      {/* VIEW 3: PRIVATE 1-TO-1 CONVERSATION MANAGER FOR SPECIAL MESSAGES */}
      {subView === 'conversations' && selectedBroadcast && (
        <div className="bg-[#0d1117] border border-[#272a31] rounded-2xl overflow-hidden grid grid-cols-1 lg:grid-cols-12 min-h-[460px]">
          {/* Left Recipient Threads List */}
          <div
            className={`lg:col-span-5 border-b lg:border-b-0 lg:border-r border-[#1f2737] flex flex-col min-w-0 ${
              activeThread ? 'hidden lg:flex' : 'flex'
            }`}
          >
            <div className="p-3.5 border-b border-[#1f2737] space-y-2.5">
              <div className="flex items-center justify-between gap-2">
                <button
                  type="button"
                  onClick={() => setSubView('history')}
                  className="text-xs font-bold text-amber-400 hover:underline flex items-center gap-1 cursor-pointer"
                >
                  <ChevronLeft className="w-4 h-4" />
                  <span>All Broadcasts</span>
                </button>
                <span className="text-[10px] font-mono-numbers text-[#8b92a2]">
                  {threads.length} Private Threads
                </span>
              </div>
              <div className="relative">
                <Search className="w-3.5 h-3.5 text-[#8b92a2] absolute left-3 top-1/2 -translate-y-1/2" />
                <input
                  type="text"
                  value={threadSearch}
                  onChange={(e) => setThreadSearch(e.target.value)}
                  placeholder="Filter by username or email..."
                  className="w-full min-w-0 bg-[#07090d] border border-[#272a31] focus:border-purple-400 rounded-xl pl-8 pr-3 py-2 text-xs text-white outline-none"
                />
              </div>
            </div>

            <div className="flex-1 overflow-y-auto divide-y divide-[#1f2737] max-h-[500px]">
              {loadingThreads ? (
                <div className="p-8 text-center text-xs text-[#8b92a2]">Loading private conversations...</div>
              ) : filteredThreads.length === 0 ? (
                <div className="p-8 text-center text-xs text-[#8b92a2]">No matching user conversations.</div>
              ) : (
                filteredThreads.map((t) => (
                  <button
                    key={t.id}
                    type="button"
                    onClick={() => openThreadDetail(t)}
                    className={`w-full p-3.5 text-left transition-colors cursor-pointer space-y-1 ${
                      activeThread?.id === t.id
                        ? 'bg-purple-500/15 border-l-2 border-purple-400'
                        : 'hover:bg-white/5'
                    }`}
                  >
                    <div className="flex items-center justify-between gap-2">
                      <span className="font-bold text-xs text-white truncate flex items-center gap-1.5">
                        <User className="w-3.5 h-3.5 text-amber-400 shrink-0" />@{t.username}
                      </span>
                      {t.admin_unread_count > 0 && (
                        <span className="px-2 py-0.5 rounded-full bg-purple-500 text-white text-[10px] font-black shrink-0">
                          {t.admin_unread_count} new
                        </span>
                      )}
                    </div>
                    {t.email && <div className="text-[10px] text-[#64748b] truncate">{t.email}</div>}
                    <p className="text-[11px] text-[#94A3B8] truncate">
                      {t.last_sender_role === 'user' ? 'User: ' : 'Admin: '}
                      {t.last_message_preview}
                    </p>
                  </button>
                ))
              )}
            </div>
          </div>

          {/* Right Private Chat Panel */}
          <div className={`lg:col-span-7 flex flex-col min-w-0 ${activeThread ? 'flex' : 'hidden lg:flex'}`}>
            {!activeThread ? (
              <div className="flex-1 flex flex-col items-center justify-center p-8 text-center space-y-2 text-[#8b92a2]">
                <Lock className="w-8 h-8 text-purple-400/60" />
                <p className="text-sm font-bold text-white">Select a User Thread</p>
                <p className="text-xs max-w-sm">
                  Each Special Message creates an isolated 1-to-1 private conversation per player. Replies never cross users.
                </p>
              </div>
            ) : (
              <>
                <div className="p-3.5 border-b border-[#1f2737] flex items-center justify-between gap-2 bg-[#0b0f17]">
                  <div className="flex items-center gap-2 min-w-0">
                    <button
                      type="button"
                      onClick={() => setActiveThread(null)}
                      className="lg:hidden p-1.5 rounded-lg bg-[#141924] border border-[#272a31] text-white cursor-pointer"
                      aria-label="Back to threads"
                    >
                      <ChevronLeft className="w-4 h-4" />
                    </button>
                    <div className="min-w-0">
                      <div className="text-xs font-bold text-white truncate">@{activeThread.username}</div>
                      <div className="text-[10px] text-[#64748b] truncate">
                        Private Thread · {activeThread.email || activeThread.user_id}
                      </div>
                    </div>
                  </div>
                  <span className="px-2 py-0.5 rounded-full bg-purple-500/15 border border-purple-500/30 text-[10px] text-purple-300 font-bold shrink-0">
                    Private 1-to-1
                  </span>
                </div>

                <div className="flex-1 overflow-y-auto p-4 space-y-3 max-h-[380px] bg-[#07090d]">
                  {loadingMessages ? (
                    <div className="text-center text-xs text-[#8b92a2] py-8">Loading messages...</div>
                  ) : (
                    threadMessages.map((m) => (
                      <div
                        key={m.id}
                        className={`flex flex-col ${m.sender_role === 'admin' ? 'items-end' : 'items-start'}`}
                      >
                        <div
                          className={`max-w-[85%] rounded-2xl px-3.5 py-2.5 text-xs leading-relaxed break-words whitespace-pre-wrap ${
                            m.sender_role === 'admin'
                              ? 'bg-amber-500/15 border border-amber-500/30 text-white'
                              : 'bg-[#141924] border border-[#272a31] text-[#e2e8f0]'
                          }`}
                        >
                          <div className="flex items-center gap-2 mb-1 text-[10px] font-bold">
                            <span className={m.sender_role === 'admin' ? 'text-amber-300' : 'text-purple-300'}>
                              {m.sender_role === 'admin' ? 'EarnFlow Admin' : `@${activeThread.username}`}
                            </span>
                            <span className="text-[#64748b] font-mono-numbers">
                              {new Date(m.created_at).toLocaleString()}
                            </span>
                          </div>
                          {m.body}
                        </div>
                      </div>
                    ))
                  )}
                </div>

                <form onSubmit={handleAdminSendReply} className="p-3 border-t border-[#1f2737] flex items-end gap-2 bg-[#0b0f17]">
                  <textarea
                    rows={2}
                    maxLength={2000}
                    value={replyText}
                    onChange={(e) => setReplyText(e.target.value)}
                    placeholder={`Reply privately to @${activeThread.username}...`}
                    className="flex-1 min-w-0 bg-[#07090d] border border-[#272a31] focus:border-purple-400 rounded-xl px-3 py-2 text-xs text-white outline-none resize-none"
                  />
                  <button
                    type="submit"
                    disabled={sendingReply || !replyText.trim()}
                    className="btn-gold px-4 py-2.5 rounded-xl text-xs font-black flex items-center gap-1.5 cursor-pointer disabled:opacity-50 min-h-[42px] shrink-0"
                  >
                    <Send className="w-3.5 h-3.5 text-black" />
                    <span>{sendingReply ? 'Sending...' : 'Reply'}</span>
                  </button>
                </form>
              </>
            )}
          </div>
        </div>
      )}

      {/* Confirmation Modal Before Broadcasting To All Users */}
      {confirmSendModal && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/80 backdrop-blur-sm">
          <div className="w-full max-w-md rounded-2xl bg-[#0d1117] border border-amber-500/30 p-5 space-y-4 shadow-2xl">
            <div className="flex items-start justify-between gap-2">
              <div className="flex items-center gap-2.5">
                <Megaphone className="w-5 h-5 text-amber-400 shrink-0" />
                <h4 className="font-display font-black text-base text-white">Send Broadcast to All Users?</h4>
              </div>
              <button
                type="button"
                onClick={() => setConfirmSendModal(null)}
                className="text-[#8b92a2] hover:text-white cursor-pointer"
              >
                <X className="w-4 h-4" />
              </button>
            </div>
            <p className="text-xs text-[#94A3B8] leading-relaxed">
              This will deliver this message into every active registered user's notification inbox on the backend.
            </p>
            <div className="flex items-center justify-end gap-2 pt-2">
              <button
                type="button"
                disabled={submitting}
                onClick={() => setConfirmSendModal(null)}
                className="px-4 py-2 rounded-xl bg-[#141924] border border-[#272a31] text-xs font-bold text-[#94A3B8] cursor-pointer"
              >
                Cancel
              </button>
              <button
                type="button"
                disabled={submitting}
                onClick={() =>
                  confirmSendModal.mode === 'existing' && confirmSendModal.broadcastId
                    ? handleSendExisting(confirmSendModal.broadcastId)
                    : handleSaveOrSend('send_now')
                }
                className="btn-gold px-4 py-2 rounded-xl text-xs font-black flex items-center gap-1.5 cursor-pointer"
              >
                <Send className="w-3.5 h-3.5 text-black" />
                <span>{submitting ? 'Delivering...' : 'Confirm & Send'}</span>
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
