import React from 'react';
import { 
  ShieldCheck, 
  Mail 
} from 'lucide-react';
import { useLottery } from '../context/LotteryContext';

export interface PrivacyPolicyPageProps {
  onBackToHome?: () => void;
  onNavigateToTab?: (tabId: string) => void;
}

export default function PrivacyPolicyPage({ onBackToHome, onNavigateToTab }: PrivacyPolicyPageProps) {
  const { platformSettings, setActiveTab } = useLottery();
  const supportEmail = platformSettings?.supportEmail?.trim() || 'earnflow.user@gmail.com';

  // Ensure Privacy Policy page opens from the very top on all devices
  React.useEffect(() => {
    const mainEl = document.getElementById('main-content');
    if (mainEl) {
      mainEl.scrollTo({ top: 0, left: 0, behavior: 'instant' });
    }
    window.scrollTo({ top: 0, left: 0, behavior: 'instant' });
  }, []);

  const handleContactSupport = () => {
    if (onNavigateToTab) {
      onNavigateToTab('contact');
    } else {
      setActiveTab('contact');
    }
  };

  return (
    <div className="max-w-4xl 2xl:max-w-5xl mx-auto px-3 xs:px-4 sm:px-6 lg:px-8 py-4 sm:py-6 lg:py-8 animate-in fade-in duration-200 text-left">
      
      {/* Top Header */}
      <div className="pb-4 sm:pb-6 border-b border-[#1F2737] space-y-2">
        <div className="flex items-center gap-2">
          <span className="px-2.5 py-0.5 rounded-full bg-emerald-500/15 border border-emerald-500/30 text-emerald-300 font-mono-numbers text-[10px] sm:text-xs font-bold inline-flex items-center gap-1.5">
            <ShieldCheck className="w-3.5 h-3.5 text-emerald-400" />
            <span>Official Privacy Governance</span>
          </span>
          <span className="text-[11px] font-mono-numbers text-[#94A3B8]">
            Effective: November 2026
          </span>
        </div>
        <h1 className="font-display font-black text-xl xs:text-2xl sm:text-3xl lg:text-4xl text-white tracking-tight leading-tight">
          Privacy Policy
        </h1>
        <p className="text-xs sm:text-sm text-[#94A3B8]">
          Data Governance, Protection Protocols, and Privacy Standards of EarnFlow.in
        </p>
      </div>

      {/* Main Privacy Document Sheet */}
      <article className="mt-6 sm:mt-8 bg-[#0D121D] border border-[#1F2737] rounded-2xl p-4 xs:p-5 sm:p-8 lg:p-10 space-y-6 sm:space-y-8 text-xs sm:text-sm text-[#CBD5E1] leading-relaxed shadow-xl">
        
        {/* Document Preamble */}
        <section className="space-y-3 pb-6 border-b border-[#1F2737]/70">
          <p className="font-medium text-white">
            EarnFlow.in (&quot;we&quot;, &quot;us&quot;, &quot;our&quot;, or the &quot;Platform&quot;) respects your personal privacy and is committed to protecting your personal data through robust encryption, minimal data collection, and strict data governance protocols.
          </p>
          <p className="text-[#94A3B8]">
            This Privacy Policy explains how we collect, process, maintain, and safeguard your information when you visit, create an account, or participate in online Four-Digit Lottery events on EarnFlow.in. By accessing the Platform, you consent to the practices described in this document.
          </p>
        </section>

        {/* 1. Introduction & Core Principles */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">1.</span>
            Introduction &amp; Core Principles
          </h2>
          <p>
            We adhere to the principle of data minimization: we collect only the information strictly necessary to provide, secure, and operate the Four-Digit Lottery platform and its associated USDT wallet operations.
          </p>
          <p>
            We do not sell, rent, monetize, or lease your personal data to marketing organizations or third-party advertisers. All data handling is governed by strict technical access controls and cryptographic standards.
          </p>
        </section>

        {/* 2. Information We Collect */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">2.</span>
            Information We Collect
          </h2>
          <p>We collect the following categories of information when you interact with our Platform:</p>
          <ul className="list-disc pl-5 space-y-1.5 text-[#94A3B8]">
            <li><strong className="text-white">Account Information:</strong> Selected username, email address, and authentication identifiers (such as Google OAuth user ID or email OTP verification state). We never request or store your private cryptographic keys or Google account password.</li>
            <li><strong className="text-white">Google Sign-In Data (When Used):</strong> Google Profile ID, primary Email Address, Verified Email Status, and optional Display Name and Profile Picture URL provided by Google OAuth via Supabase Auth.</li>
            <li><strong className="text-white">Lottery &amp; Transaction Activity:</strong> Ticket purchases, chosen 4-digit numbers, draw participation timestamps, winning records, and USDT prize distribution entries recorded in our immutable ledger.</li>
            <li><strong className="text-white">Financial &amp; Wallet Data:</strong> Public TRC-20 wallet deposit addresses, payment order identifiers, transaction hashes, withdrawal destinations, and confirmed ledger balances. We do not store or process credit card numbers or banking passwords.</li>
            <li><strong className="text-white">Technical &amp; Device Information:</strong> Device category, browser family, operating system, display viewport size, and network connection metadata necessary to deliver responsive lottery graphics and detect automated scraping or bot interference.</li>
          </ul>
        </section>

        {/* 3. Google Sign-In, OAuth 2.0 Scopes & Limited Use */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">3.</span>
            Google Sign-In, OAuth 2.0 Scopes &amp; Limited Use
          </h2>
          <p>
            EarnFlow.in offers Google Sign-In via Supabase Auth so users can authenticate securely without creating a separate password. When you choose Sign in with Google, only basic OpenID profile and email authentication data are requested:
          </p>
          <ul className="list-disc pl-5 space-y-1.5 text-[#94A3B8]">
            <li><strong className="text-white">Google Profile ID &amp; Email Address:</strong> Used to establish your unique account identity and deliver essential security alerts or support communications.</li>
            <li><strong className="text-white">Verified Email Status:</strong> Confirms that your Google email address is verified.</li>
            <li><strong className="text-white">Display Name &amp; Profile Picture (where supplied):</strong> Used only as optional default profile context inside your account.</li>
          </ul>
          <p>
            <strong className="text-white">Strictly Limited Scope:</strong> EarnFlow.in does <strong className="text-white">not</strong> request or access your Google Drive files, Gmail messages, contact lists, calendar events, browsing history, or Google account password.
          </p>
          <p>
            EarnFlow.in&apos;s use of information received from Google APIs adheres to the{' '}
            <a
              href="https://developers.google.com/terms/api-services-user-data-policy"
              target="_blank"
              rel="noopener noreferrer"
              className="text-emerald-400 font-semibold hover:underline"
            >
              Google API Services User Data Policy
            </a>
            , including its Limited Use requirements. Google user data is used solely to authenticate your session and manage your EarnFlow.in account and is never sold or shared with third-party advertisers.
          </p>
          <p>
            <strong className="text-white">Revoking Google Access:</strong> You may disconnect EarnFlow.in from your Google account at any time on your{' '}
            <a
              href="https://myaccount.google.com/permissions"
              target="_blank"
              rel="noopener noreferrer"
              className="text-emerald-400 font-semibold hover:underline"
            >
              Google Account Permissions page
            </a>
            .
          </p>
        </section>

        {/* 4. How We Use Collected Information */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">4.</span>
            How We Use Collected Information
          </h2>
          <p>The information we collect is utilized strictly for legitimate operational purposes:</p>
          <ul className="list-disc pl-5 space-y-1.5 text-[#94A3B8]">
            <li>Authenticating your player session and maintaining account security.</li>
            <li>Registering your valid 4-digit ticket selections and associating them with specific draw rooms.</li>
            <li>Executing cryptographic draw results and automatically distributing jackpot prize allocations.</li>
            <li>Processing TRC-20 deposit validations and 24-hour withdrawal requests.</li>
            <li>Detecting and mitigating multi-accounting, automated scalping bots, and malicious exploits.</li>
            <li>Providing technical customer support and responding to player inquiries sent via {supportEmail}.</li>
          </ul>
        </section>

        {/* 5. Blockchain & Financial Ledger Transparency */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">5.</span>
            Blockchain &amp; Financial Ledger Transparency
          </h2>
          <p>
            Lottery ticket purchases and payouts are denominated in USDT on the Tron (TRC-20) blockchain. Due to the inherent architecture of decentralized distributed ledgers, public blockchain transactions (including wallet addresses, transaction hashes, and transfer amounts) are permanently visible on public block explorers.
          </p>
          <p>
            Users acknowledge that blockchain records are public, decentralized, and immutable, and cannot be modified or erased once broadcasted to the network.
          </p>
        </section>

        {/* 6. Data Security & Technical Safeguards */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">6.</span>
            Data Security &amp; Technical Safeguards
          </h2>
          <p>
            We implement layered technical and organizational safeguards to protect your account data from unauthorized access, alteration, disclosure, or destruction. All data transmissions between your browser and our services are encrypted in transit via TLS / HTTPS.
          </p>
          <p>
            On our Supabase cloud infrastructure, underlying database storage and automated backups use provider-managed AES-256 encryption at rest, while PostgreSQL Row-Level Security (RLS) policies enforce row-level isolation so users can access only their own private wallet, ticket, and profile records. Payment webhooks and backend edge calls use cryptographic signature/JWT verification.
          </p>
        </section>

        {/* 7. Cookies & Local Storage Practices */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">7.</span>
            Cookies &amp; Local Storage Practices
          </h2>
          <p>
            EarnFlow.in uses strictly necessary session cookies and browser LocalStorage items to preserve your authenticated session, remember sound preferences, and store UI sidebar states.
          </p>
          <p>
            We do not use invasive third-party cross-site advertising trackers or analytics beacons that monitor your web browsing activity across external sites.
          </p>
        </section>

        {/* 8. Data Sharing, Payment Gateway & Legal Disclosure */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">8.</span>
            Data Sharing, Payment Gateway &amp; Legal Disclosure
          </h2>
          <p>
            We do not sell, rent, or trade your personal information. Information is shared only with essential technical infrastructure providers and under legal compulsion where required:
          </p>
          <ul className="list-disc pl-5 space-y-1.5 text-[#94A3B8]">
            <li><strong className="text-white">NOWPayments (TRC-20 Deposit Gateway):</strong> When you initiate a USDT (TRC-20) deposit, our backend payment API transmits only payment-order parameters (requested deposit amount, currency <code className="text-emerald-300">usdttrc20</code>, generated order reference ID, and callback/redirect URLs) to NOWPayments to generate a non-custodial deposit address. Your email address and Google profile details are not sent to NOWPayments. We receive invoice identifiers, deposit address, expected payment amount, and signed IPN payment status notifications to verify and credit your wallet; NOWPayments processes payment-order metadata subject to its own payment-gateway compliance obligations.</li>
            <li><strong className="text-white">Supabase Inc.:</strong> Managed PostgreSQL database, Edge Functions, and authentication infrastructure enforcing Row-Level Security (RLS) and provider-managed infrastructure encryption.</li>
            <li><strong className="text-white">Google LLC:</strong> OAuth 2.0 identity authentication provider used only when you elect Google Sign-In.</li>
            <li><strong className="text-white">Hosting, CDN &amp; Security Infrastructure:</strong> Content delivery and DDoS protection providers handling standard network request routing.</li>
            <li><strong className="text-white">Legal Authorities:</strong> Account or transaction records may be disclosed when strictly required by applicable law, a valid court order, an enforceable subpoena, or statutory regulatory process.</li>
          </ul>
        </section>

        {/* 9. Data Retention & Deletion Policy */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">9.</span>
            Data Retention &amp; Deletion Policy
          </h2>
          <p>
            Active account data is retained for the lifespan of your account. Deletion is handled on a <strong className="text-white">request-based</strong> workflow rather than automated self-service purge: you may request account closure and removal of eligible personal profile identifiers by emailing{' '}
            <a href={`mailto:${supportEmail}`} className="text-emerald-400 font-semibold hover:underline">
              {supportEmail}
            </a>
            .
          </p>
          <p>
            Following identity verification, administrative deletion removes eligible account profile identifiers, subject to mandatory exceptions: immutable TRON blockchain transaction hashes, financial deposit/withdrawal/payout ledger entries, and anti-fraud or compliance audit records are retained where required for accounting integrity, fraud prevention, and statutory obligations, and encrypted infrastructure backups cycle out according to provider retention schedules.
          </p>
        </section>

        {/* 10. User Privacy Rights */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">10.</span>
            User Privacy Rights
          </h2>
          <p>
            Depending on your jurisdiction, you may exercise privacy rights regarding your personal information:
          </p>
          <ul className="list-disc pl-5 space-y-1.5 text-[#94A3B8]">
            <li>The right to request information about personal data associated with your account.</li>
            <li>The right to correct your username or linked TRC-20 wallet address directly in your Profile settings or via support.</li>
            <li>The right to request account closure and administrative deletion of eligible personal identifiers by contacting <strong className="text-white">{supportEmail}</strong> (subject to financial ledger and legal retention requirements described above).</li>
            <li>The right to revoke Google Sign-In permissions at any time through{' '}
              <a
                href="https://myaccount.google.com/permissions"
                target="_blank"
                rel="noopener noreferrer"
                className="text-emerald-400 hover:underline"
              >
                Google Account Permissions
              </a>.
            </li>
          </ul>
        </section>

        {/* 11. Children's Privacy (Strictly 18+) */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">11.</span>
            Underage Gaming &amp; Minors (Strict 18+ Policy)
          </h2>
          <p>
            EarnFlow.in is exclusively intended for adults aged eighteen (18) or older. We do not knowingly collect or solicit personal information from children or minors. If we discover that an account has been registered by a minor, the account and eligible profile records will be terminated immediately.
          </p>
        </section>

        {/* 12. Policy Modifications & Amendments */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">12.</span>
            Policy Modifications &amp; Amendments
          </h2>
          <p>
            We may update this Privacy Policy from time to time to reflect operational, legal, or regulatory modifications. Any revisions will be published on this page with an updated effective notice. We encourage players to review this page periodically.
          </p>
        </section>

        {/* 13. Contact Governance Desk & Support */}
        <section className="space-y-3">
          <h2 className="font-display font-bold text-base sm:text-lg text-white flex items-center gap-2">
            <span className="text-emerald-400 font-mono-numbers">13.</span>
            Contact Governance Desk &amp; Support
          </h2>
          <p>
            For questions, data subject requests, or privacy compliance inquiries, please contact our Data Governance desk:
          </p>
          <div className="p-4 rounded-xl bg-[#090D16] border border-[#1F2737] flex items-center gap-3 mt-3">
            <Mail className="w-5 h-5 text-emerald-400 shrink-0" />
            <div>
              <span className="text-[10px] text-[#94A3B8] uppercase font-bold block">Privacy &amp; Data Desk</span>
              <a href={`mailto:${supportEmail}`} className="text-sm font-bold text-emerald-400 hover:underline">
                {supportEmail}
              </a>
            </div>
          </div>
        </section>

      </article>

      {/* Footer Support Banner */}
      <div className="mt-6 sm:mt-8 p-4 xs:p-5 rounded-2xl bg-[#0D121D] border border-emerald-500/20 flex flex-col sm:flex-row items-start sm:items-center justify-between gap-3 sm:gap-4 shadow-lg">
        <div className="space-y-0.5">
          <h3 className="font-bold text-xs sm:text-sm text-white">Have questions about your privacy or data?</h3>
          <p className="text-[11px] sm:text-xs text-[#94A3B8] leading-normal">
            Our data protection team is available to assist you with any questions or requests.
          </p>
        </div>
        <button
          type="button"
          onClick={handleContactSupport}
          className="w-full sm:w-auto px-4 py-2 sm:py-2.5 rounded-xl bg-emerald-500 hover:bg-emerald-400 text-black font-extrabold text-xs transition-colors shrink-0 flex items-center justify-center gap-1.5 cursor-pointer shadow-md shadow-emerald-500/20 active:scale-95"
        >
          <Mail className="w-3.5 h-3.5" />
          <span>Contact Support</span>
        </button>
      </div>

    </div>
  );
}
