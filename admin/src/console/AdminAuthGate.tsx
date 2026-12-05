import React, { useState } from 'react';
import { useLottery } from '../../../src/context/LotteryContext';
import { supabase } from '../../../src/lib/supabase';
import { Lock, AlertCircle, ArrowRight, Mail, Loader2, ShieldCheck, ExternalLink } from 'lucide-react';

interface AdminAuthGateProps {
  onAuthenticated: () => void;
}

export default function AdminAuthGate({ onAuthenticated }: AdminAuthGateProps) {
  const { loginWithEmail, logout } = useLottery();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  const userAppUrl =
    (typeof import.meta !== 'undefined' && (import.meta as any).env?.VITE_USER_APP_URL) ||
    'https://earnflow.in';

  // Server-authoritative Admin & Super Admin Login via Supabase Auth + is_admin()/is_super_admin() RPCs
  const handleAccountLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    const cleanEmail = email.trim();
    if (!cleanEmail || !password) {
      setError('Please enter administrator email and password.');
      return;
    }
    setError('');
    setLoading(true);

    try {
      const res = await loginWithEmail(cleanEmail, password);
      if (res.error) throw res.error;

      const [{ data: isAdmin, error: admErr }, { data: isSuperAdmin, error: supErr }] = await Promise.all([
        supabase.rpc('is_admin'),
        supabase.rpc('is_super_admin')
      ]);

      if ((admErr || isAdmin !== true) && (supErr || isSuperAdmin !== true)) {
        await logout();
        setError('Access Denied: Server verification confirmed this account does not hold Admin or Super Admin authorization.');
        return;
      }

      onAuthenticated();
    } catch (err: any) {
      setError(err?.message || 'Invalid email or password.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="min-h-screen bg-[#07090d] flex items-center justify-center p-3 xs:p-4 relative overflow-hidden">
      <div className="absolute top-1/2 left-1/2 -translate-x-1/2 -translate-y-1/2 w-[500px] h-[500px] bg-amber-500/5 blur-[120px] rounded-full pointer-events-none" />

      <div className="w-full max-w-md bg-[#0d1117] border border-amber-500/30 rounded-2xl xs:rounded-3xl p-4.5 xs:p-6 sm:p-8 shadow-[0_0_50px_rgba(245,196,81,0.1)] relative z-10">
        <div className="text-center mb-5 sm:mb-6">
          <div className="w-12 h-12 xs:w-14 xs:h-14 rounded-2xl bg-amber-500/10 border border-amber-500/30 flex items-center justify-center mx-auto mb-2.5 sm:mb-3 text-[#ffd700] shadow-inner">
            <Lock className="w-6 h-6 xs:w-7 xs:h-7" />
          </div>
          <span className="text-[9px] xs:text-[10px] font-mono-numbers px-2 py-0.5 xs:px-2.5 xs:py-1 rounded bg-amber-500/10 text-amber-400 border border-amber-500/30 uppercase font-bold tracking-wider">
            Authorized Admins &amp; Super Admins Only
          </span>
          <h1 className="font-display font-black text-lg xs:text-xl sm:text-2xl text-white mt-2">
            EarnFlow Admin Console
          </h1>
          <p className="text-xs text-[#9b8f7c] mt-1">
            Isolated Server-Verified Governance Application
          </p>
        </div>

        {error && (
          <div role="alert" className="mb-5 p-3 rounded-xl bg-red-950/40 border border-red-500/40 text-red-300 text-xs flex items-center gap-2">
            <AlertCircle className="w-4 h-4 shrink-0 text-red-400" />
            <span>{error}</span>
          </div>
        )}

        <form onSubmit={handleAccountLogin} noValidate className="space-y-3.5">
          <div>
            <label className="block text-xs text-[#9b8f7c] font-semibold mb-1">
              Administrator Email:
            </label>
            <div className="relative">
              <Mail className="w-4 h-4 text-[#64748b] absolute left-3.5 top-1/2 -translate-y-1/2" />
              <input
                type="email"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                placeholder="admin@gmail.com"
                className="w-full bg-[#07090d] border border-[#272a31] focus:border-[#ffd700] rounded-xl pl-10 pr-3 py-2.5 text-xs text-white outline-none transition-colors"
                required
              />
            </div>
          </div>

          <div>
            <label className="block text-xs text-[#9b8f7c] font-semibold mb-1">
              Password:
            </label>
            <div className="relative">
              <Lock className="w-4 h-4 text-[#64748b] absolute left-3.5 top-1/2 -translate-y-1/2" />
              <input
                type="password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="••••••••"
                className="w-full bg-[#07090d] border border-[#272a31] focus:border-[#ffd700] rounded-xl pl-10 pr-3 py-2.5 text-xs text-white outline-none transition-colors"
                required
              />
            </div>
          </div>

          <div className="flex items-start gap-2 rounded-xl bg-emerald-950/20 border border-emerald-500/20 p-2.5 text-[10px] text-[#9b8f7c]">
            <ShieldCheck className="w-4 h-4 text-emerald-400 shrink-0 mt-0.5" />
            <span>
              Authorization requires an authenticated Supabase session verified server-side via{' '}
              <code className="text-emerald-400 font-bold">is_admin()</code> /{' '}
              <code className="text-emerald-400 font-bold">is_super_admin()</code>.
            </span>
          </div>

          <button
            type="submit"
            disabled={loading}
            className="w-full py-2.5 rounded-xl btn-gold text-xs font-bold flex items-center justify-center gap-2 shadow-lg cursor-pointer disabled:opacity-50 mt-2"
          >
            {loading ? (
              <Loader2 className="w-4 h-4 animate-spin" />
            ) : (
              <>
                <span>Sign In to Admin Console</span>
                <ArrowRight className="w-4 h-4" />
              </>
            )}
          </button>
        </form>

        <div className="mt-6 pt-4 border-t border-[#1f2737] text-center">
          <a
            href={userAppUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex items-center gap-1.5 text-xs text-[#9b8f7c] hover:text-white transition-colors"
          >
            <span>Open Public User Website</span>
            <ExternalLink className="w-3 h-3" />
          </a>
        </div>
      </div>
    </div>
  );
}
