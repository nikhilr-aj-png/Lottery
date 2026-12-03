import React, { useEffect, useState } from 'react';
import { useLottery } from '../context/LotteryContext';
import { supabase } from '../lib/supabase';
import AdminAuthGate from './AdminAuthGate';
import AdminConsole from './AdminConsole';

interface AdminPortalProps {
  onSwitchToUserLobby?: () => void;
}

export default function AdminPortal({ onSwitchToUserLobby }: AdminPortalProps) {
  const { user, profile, logout } = useLottery();
  const [serverVerifiedSuperAdmin, setServerVerifiedSuperAdmin] = useState(false);
  const [verifying, setVerifying] = useState(true);

  const verifyServerSuperAdmin = async () => {
    if (!user?.id) {
      setServerVerifiedSuperAdmin(false);
      setVerifying(false);
      return;
    }
    setVerifying(true);
    try {
      const { data, error } = await supabase.rpc('is_super_admin');
      setServerVerifiedSuperAdmin(!error && data === true && profile?.role === 'super_admin');
    } catch {
      setServerVerifiedSuperAdmin(false);
    } finally {
      setVerifying(false);
    }
  };

  useEffect(() => {
    void verifyServerSuperAdmin();
  }, [user?.id, profile?.role]);

  const handleLogout = async () => {
    setServerVerifiedSuperAdmin(false);
    await logout();
    if (onSwitchToUserLobby) {
      onSwitchToUserLobby();
    } else {
      window.location.hash = '';
      window.location.href = '/';
    }
  };

  if (verifying) {
    return (
      <div className="min-h-screen bg-[#07090d] flex items-center justify-center text-xs text-[#9b8f7c]">
        Verifying server-side Super Admin authorization...
      </div>
    );
  }

  if (!user?.id || !serverVerifiedSuperAdmin) {
    return (
      <AdminAuthGate
        onAuthenticated={() => {
          void verifyServerSuperAdmin();
        }}
        onCancel={onSwitchToUserLobby}
      />
    );
  }

  return <AdminConsole onLogout={handleLogout} onSwitchToUserLobby={onSwitchToUserLobby} />;
}
