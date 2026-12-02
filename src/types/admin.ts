import { GameId } from './games';

export type AdminRole = 'admin' | 'superadmin' | 'moderator' | 'support';

export type AdminTab = 
  | 'overview' 
  | 'games-management' 
  | 'pools' 
  | 'games' 
  | 'game-rounds' 
  | 'withdrawals' 
  | 'deposits'
  | 'users' 
  | 'support' 
  | 'notifications-broadcast'
  | 'settings';

export type BroadcastMessageType = 'normal' | 'special';
export type BroadcastStatus = 'draft' | 'scheduled' | 'sending' | 'sent' | 'cancelled';

export interface BroadcastRecord {
  id: string;
  message_type: BroadcastMessageType;
  title: string;
  content: string;
  link_platform: 'youtube' | 'instagram' | 'facebook' | null;
  link_url: string | null;
  status: BroadcastStatus;
  scheduled_for: string | null;
  sent_at: string | null;
  total_recipients: number;
  delivered_count: number;
  read_count: number;
  reply_count: number;
  unread_reply_count: number;
  thread_count: number;
  created_at: string;
  updated_at: string;
}

export interface BroadcastThreadSummary {
  id: string;
  broadcast_id: string;
  user_id: string;
  username: string;
  email: string | null;
  status: 'open' | 'closed';
  user_unread_count: number;
  admin_unread_count: number;
  last_message_at: string;
  last_message_preview: string | null;
  last_sender_role: 'admin' | 'user' | null;
  user_reply_count: number;
  has_read_broadcast: boolean;
  created_at: string;
}

export interface BroadcastMessageEntry {
  id: string;
  thread_id: string;
  sender_role: 'admin' | 'user';
  body: string;
  is_read_by_user: boolean;
  is_read_by_admin?: boolean;
  created_at: string;
}

export interface AdminStats {
  totalUsers: number;
  activeUsers24h: number;
  totalVolume: number;
  totalDeposits: number;
  totalWithdrawals: number;
  totalPlatformProfit: number;
  activeLotteryPools: number;
  pendingWithdrawalsCount: number;
}

export interface AdminGameConfig {
  id: GameId;
  name: string;
  isEnabled: boolean;
  minStake: number;
  maxStake: number;
  houseEdgePercent: number;
  maxPayoutMultiplier: number;
  maintenanceMode: boolean;
}

export interface UserAuditRecord {
  id: string;
  email: string;
  username: string;
  role: string;
  balance: number;
  totalWagered: number;
  totalDeposited: number;
  totalWithdrawn: number;
  isBanned: boolean;
  createdAt: string;
  lastLogin?: string;
}

