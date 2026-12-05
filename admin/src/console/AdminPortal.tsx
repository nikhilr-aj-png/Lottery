import React, { useEffect, useState } from 'react';
import { ShieldAlert, LogOut } from 'lucide-react';
import { useLottery } from '../../../src/context/LotteryContext';
import { supabase } from '../../../src/lib/supabase';
import AdminAuthGate from './AdminAuthGate';
import AdminConsole from './AdminConsole';

export default function AdminPortal() {
  const { user, profile, authLoading, logout } = useLottery();
  const [serverVerifiedAdmin, setServerVerifiedAdmin] = useState(false);
  const [serverVerifiedSuperAdmin, setServerVerifiedSuperAdmin] = useState(false);
  const [verifying, setVerifying] = useState(true);

  const verifyServerAdminAuthorization = async () => {
    if (!user?.id) {
      setServerVerifiedAdmin(false);
      setServerVerifiedSuperAdmin(false);
      setVerifying(false);
      return;
    }
    setVerifying(true);
    try {
      const [{ data: isAdm, error: admErr }, { data: isSup, error: supErr }] = await Promise.all([
        supabase.rpc('is_admin'),
        supabase.rpc('is_super_admin')
      ]);
      const role = String(profile?.role || '').toLowerCase();
      const admAllowed = !admErr && isAdm === true && ['admin', 'super_admin'].includes(role);
      const supAllowed = !supErr && isSup === true && role === 'super_admin';
      setServerVerifiedAdmin(admAllowed);
      setServerVerifiedSuperAdmin(supAllowed);
    } catch {
      setServerVerifiedAdmin(false);
      setServerVerifiedSuperAdmin(false);
    } finally {
      setVerifying(false);
    }
  };

  useEffect(() => {
    if (authLoading) return;
    void verifyServerAdminAuthorization();
  }, [authLoading, user?.id, profile?.role]);

  const handleLogout = async () => {
    setServerVerifiedAdmin(false);
    setServerVerifiedSuperAdmin(false);
    await logout();
    if (typeof window !== 'undefined' && window.location.pathname !== '/') {
      try {
        window.history.replaceState(null, '', '/');
      } catch { }
    }
  };

  if (authLoading || verifying) {
    return (
      <div className="min-h-screen bg-[#07090d] flex items-center justify-center text-xs text-[#9b8f7c]">
        Verifying server-side Admin authorization...
      </div>
    );
  }

  if (!user?.id) {
    return (
      <AdminAuthGate
        onAuthenticated={() => {
          void verifyServerAdminAuthorization();
        }}
      />
    );
  }

  if (!serverVerifiedAdmin) {
    return (
      <div className="min-h-screen bg-[#07090d] flex items-center justify-center p-4" data-testid="admin-forbidden-screen">
        <div className="w-full max-w-md bg-[#0d1117] border border-red-500/40 rounded-3xl p-6 sm:p-8 text-center shadow-2xl">
          <div className="w-14 h-14 rounded-2xl bg-red-500/10 border border-red-500/30 flex items-center justify-center mx-auto mb-3 text-red-400">
            <ShieldAlert className="w-7 h-7" />
          </div>
          <span className="text-[10px] font-mono-numbers px-2.5 py-1 rounded bg-red-500/10 text-red-400 border border-red-500/30 uppercase font-bold tracking-wider">
            403 Forbidden
          </span>
          <h1 className="font-display font-bold text-xl text-white mt-3">
            Admin Access Denied
          </h1>
          <p className="text-xs text-[#9b8f7c] mt-2 leading-relaxed">
            Your account (<strong className="text-white">@{profile?.username || user.email}</strong>) has role{' '}
            <span className="font-mono text-amber-400">&apos;{profile?.role || 'user'}&apos;</span>.
          </p>
          <p className="text-xs text-red-300 mt-2 font-medium">
            Only server-verified Admin and Super Admin accounts can access the Admin App.
          </p>
          <div className="mt-6 flex flex-col gap-2">
            <button
              type="button"
              onClick={handleLogout}
              className="w-full py-2.5 rounded-xl bg-red-950/40 hover:bg-red-950/70 border border-red-500/40 text-xs text-red-300 font-bold flex items-center justify-center gap-2 cursor-pointer transition-colors"
            >
              <LogOut className="w-4 h-4" />
              <span>Sign Out &amp; Switch Admin Account</span>
            </button>
          </div>
        </div>
      </div>
    );
  }

  return <AdminConsole isSuperAdmin={serverVerifiedSuperAdmin} onLogout={handleLogout} />;
}
