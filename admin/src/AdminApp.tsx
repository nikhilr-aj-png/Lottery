import React from 'react';
import { LotteryProvider } from '../../src/context/LotteryContext';
import AdminPortal from '../../src/admin/AdminPortal';
import Toast from '../../src/components/Toast';
import { ShieldAlert } from 'lucide-react';

interface ErrorBoundaryState {
  hasError: boolean;
  error: any;
}

class AdminErrorBoundary extends React.Component<{ children: React.ReactNode }, ErrorBoundaryState> {
  constructor(props: { children: React.ReactNode }) {
    super(props);
    this.state = { hasError: false, error: null };
  }

  static getDerivedStateFromError(error: any) {
    return { hasError: true, error };
  }

  componentDidCatch(error: any, errorInfo: any) {
    console.error('Admin App Error Caught:', error, errorInfo);
  }

  render() {
    if (this.state.hasError) {
      return (
        <div className="min-h-screen bg-[#07090d] text-[#e1e2eb] flex items-center justify-center p-4">
          <div className="max-w-md w-full bg-[#0d1117] border border-amber-500/30 rounded-2xl p-6 text-center space-y-4 shadow-2xl">
            <div className="w-14 h-14 rounded-2xl bg-amber-500/10 border border-amber-500/30 flex items-center justify-center mx-auto text-amber-400">
              <ShieldAlert className="w-7 h-7" />
            </div>
            <h2 className="font-display font-extrabold text-xl text-white">
              Admin Console Recovery
            </h2>
            <p className="text-xs text-[#9b8f7c]">
              {this.state.error?.message || 'An unexpected error occurred in the Admin Console.'}
            </p>
            <button
              type="button"
              onClick={() => {
                this.setState({ hasError: false, error: null });
                window.location.href = '/';
              }}
              className="w-full py-2.5 rounded-xl bg-amber-500 hover:bg-amber-400 text-black font-bold text-xs uppercase tracking-wider cursor-pointer"
            >
              Reload Admin Console
            </button>
          </div>
        </div>
      );
    }
    return this.props.children;
  }
}

export default function AdminApp() {
  return (
    <AdminErrorBoundary>
      <LotteryProvider appMode="admin">
        <AdminPortal />
        <Toast />
      </LotteryProvider>
    </AdminErrorBoundary>
  );
}
