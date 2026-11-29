import React, { createContext, useContext, useState, useEffect, ReactNode } from 'react';

interface BeforeInstallPromptEvent extends Event {
  readonly platforms: string[];
  readonly userChoice: Promise<{
    outcome: 'accepted' | 'dismissed';
    platform: string;
  }>;
  prompt(): Promise<void>;
}

export interface PwaContextType {
  isInstallable: boolean;
  isInstalled: boolean;
  isIOS: boolean;
  hasNativePrompt: boolean;
  triggerInstall: () => Promise<void>;
  showInstallModal: boolean;
  setShowInstallModal: React.Dispatch<React.SetStateAction<boolean>>;
  bannerDismissed: boolean;
  dismissBanner: () => void;
}

const PwaContext = createContext<PwaContextType | null>(null);

export function PwaProvider({ children }: { children: ReactNode }) {
  const [deferredPrompt, setDeferredPrompt] = useState<BeforeInstallPromptEvent | null>(null);
  const [isInstallable, setIsInstallable] = useState<boolean>(false);
  const [isInstalled, setIsInstalled] = useState<boolean>(false);
  const [isIOS, setIsIOS] = useState<boolean>(false);
  const [showInstallModal, setShowInstallModal] = useState<boolean>(false);
  const [bannerDismissed, setBannerDismissed] = useState<boolean>(false);

  useEffect(() => {
    const nav = window.navigator as unknown as {
      standalone?: boolean;
      getInstalledRelatedApps?: () => Promise<Array<{ platform?: string }>>;
    };
    const standaloneQuery = window.matchMedia?.('(display-mode: standalone)');

    const checkStandalone = () =>
      Boolean(
        standaloneQuery?.matches ||
          nav.standalone === true ||
          document.referrer.includes('android-app://')
      );

    // 1. Check standalone mode or previously persisted PWA installation
    const persistedInstalled = (() => {
      try {
        return localStorage.getItem('earnflow_pwa_installed') === '1';
      } catch {
        return false;
      }
    })();

    const isStandalone = checkStandalone();
    if (isStandalone) {
      setIsInstalled(true);
      try {
        localStorage.setItem('earnflow_pwa_installed', '1');
      } catch {}
    } else if (persistedInstalled) {
      setIsInstalled(true);
    }

    // 2. Check if iOS device (Safari supports manual Add to Home Screen when not installed)
    const userAgent = window.navigator.userAgent.toLowerCase();
    const isIosDevice = /iphone|ipad|ipod/.test(userAgent);
    setIsIOS(isIosDevice);

    if (isIosDevice && !isStandalone && !persistedInstalled) {
      setIsInstallable(true);
    }

    // Check Chromium installed related apps API when available
    if (typeof nav.getInstalledRelatedApps === 'function') {
      nav
        .getInstalledRelatedApps()
        .then((apps) => {
          if (Array.isArray(apps) && apps.length > 0) {
            setIsInstalled(true);
            setIsInstallable(false);
            try {
              localStorage.setItem('earnflow_pwa_installed', '1');
            } catch {}
          }
        })
        .catch(() => {});
    }

    // 3. Check dismissal preference from localStorage
    const dismissedTime = localStorage.getItem('earnflow_pwa_banner_dismissed');
    if (dismissedTime) {
      const daysSinceDismissed = (Date.now() - parseInt(dismissedTime, 10)) / (1000 * 60 * 60 * 24);
      if (daysSinceDismissed < 3) {
        setBannerDismissed(true);
      }
    }

    // 4. Register Service Worker
    if ('serviceWorker' in navigator) {
      window.addEventListener('load', () => {
        navigator.serviceWorker
          .register('/sw.js')
          .then((registration) => {
            console.log('[PWA] Service Worker registered with scope:', registration.scope);
            registration.onupdatefound = () => {
              const installingWorker = registration.installing;
              if (installingWorker) {
                installingWorker.onstatechange = () => {
                  if (installingWorker.state === 'installed' && navigator.serviceWorker.controller) {
                    console.log('[PWA] New content available; please refresh.');
                  }
                };
              }
            };
          })
          .catch((error) => {
            console.error('[PWA] Service Worker registration failed:', error);
          });
      });
    }

    // 5. Listen for beforeinstallprompt event (Chrome, Edge, Android)
    // Note: Firing beforeinstallprompt means the PWA is NOT currently installed in Chromium.
    const handleBeforeInstallPrompt = (e: Event) => {
      e.preventDefault();
      console.log('[PWA] beforeinstallprompt event captured');
      try {
        localStorage.removeItem('earnflow_pwa_installed');
      } catch {}
      setIsInstalled(false);
      setDeferredPrompt(e as BeforeInstallPromptEvent);
      setIsInstallable(true);
    };

    window.addEventListener('beforeinstallprompt', handleBeforeInstallPrompt);

    // 6. Listen for appinstalled event
    const handleAppInstalled = () => {
      console.log('[PWA] App was successfully installed');
      try {
        localStorage.setItem('earnflow_pwa_installed', '1');
        localStorage.removeItem('earnflow_pwa_banner_dismissed');
      } catch {}
      setIsInstalled(true);
      setIsInstallable(false);
      setDeferredPrompt(null);
      setShowInstallModal(false);
    };

    window.addEventListener('appinstalled', handleAppInstalled);

    // 7. Watch display-mode standalone changes live
    const handleDisplayModeChange = (ev: MediaQueryListEvent) => {
      if (ev.matches) {
        setIsInstalled(true);
        setIsInstallable(false);
        try {
          localStorage.setItem('earnflow_pwa_installed', '1');
        } catch {}
      }
    };
    standaloneQuery?.addEventListener?.('change', handleDisplayModeChange);

    return () => {
      window.removeEventListener('beforeinstallprompt', handleBeforeInstallPrompt);
      window.removeEventListener('appinstalled', handleAppInstalled);
      standaloneQuery?.removeEventListener?.('change', handleDisplayModeChange);
    };
  }, []);

  const triggerInstall = async (): Promise<void> => {
    if (deferredPrompt) {
      try {
        await deferredPrompt.prompt();
        const choiceResult = await deferredPrompt.userChoice;
        console.log('[PWA] User choice:', choiceResult.outcome);
        if (choiceResult.outcome === 'accepted') {
          try {
            localStorage.setItem('earnflow_pwa_installed', '1');
          } catch {}
          setIsInstalled(true);
          setIsInstallable(false);
        }
        setDeferredPrompt(null);
      } catch (err) {
        console.error('[PWA] Error triggering install prompt:', err);
      }
    } else if (!isInstalled) {
      setShowInstallModal(true);
    }
  };

  const dismissBanner = (): void => {
    setBannerDismissed(true);
    localStorage.setItem('earnflow_pwa_banner_dismissed', Date.now().toString());
  };

  return (
    <PwaContext.Provider
      value={{
        isInstallable,
        isInstalled,
        isIOS,
        hasNativePrompt: !!deferredPrompt,
        triggerInstall,
        showInstallModal,
        setShowInstallModal,
        bannerDismissed,
        dismissBanner
      }}
    >
      {children}
    </PwaContext.Provider>
  );
}

export function usePwa(): PwaContextType {
  const context = useContext(PwaContext);
  if (!context) {
    throw new Error('usePwa must be used within a PwaProvider');
  }
  return context;
}

