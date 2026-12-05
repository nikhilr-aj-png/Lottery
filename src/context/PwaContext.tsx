import React, { createContext, useContext, useState, useEffect, useRef, useCallback, ReactNode } from 'react';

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
  triggerInstall: () => Promise<'accepted' | 'dismissed' | 'fallback' | 'unavailable'>;
  showInstallModal: boolean;
  setShowInstallModal: React.Dispatch<React.SetStateAction<boolean>>;
  bannerDismissed: boolean;
  dismissBanner: () => void;
}

const PwaContext = createContext<PwaContextType | null>(null);

export function PwaProvider({ children }: { children: ReactNode }) {
  const deferredPromptRef = useRef<BeforeInstallPromptEvent | null>(null);
  const isPromptingRef = useRef<boolean>(false);
  const [hasNativePrompt, setHasNativePrompt] = useState<boolean>(false);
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
    const minimalUiQuery = window.matchMedia?.('(display-mode: minimal-ui)');

    const checkStandalone = () =>
      Boolean(
        standaloneQuery?.matches ||
          minimalUiQuery?.matches ||
          nav.standalone === true ||
          document.referrer.includes('android-app://')
      );

    // 1. Check standalone mode or previously persisted Chromium PWA installation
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
      setIsInstallable(false);
      try {
        localStorage.setItem('earnflow_pwa_installed', '1');
      } catch {}
    } else if (persistedInstalled) {
      setIsInstalled(true);
    } else {
      setIsInstalled(false);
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
            deferredPromptRef.current = null;
            setHasNativePrompt(false);
            try {
              localStorage.setItem('earnflow_pwa_installed', '1');
            } catch {}
          }
        })
        .catch(() => {});
    }

    // 3. Check dismissal preference from localStorage
    try {
      const dismissedTime = localStorage.getItem('earnflow_pwa_banner_dismissed');
      if (dismissedTime) {
        const daysSinceDismissed = (Date.now() - parseInt(dismissedTime, 10)) / (1000 * 60 * 60 * 24);
        if (daysSinceDismissed < 3) {
          setBannerDismissed(true);
        }
      }
    } catch {}

    // 4. Register Service Worker cleanly (handle already-loaded document & cleanup; skip in native Android WebView bundle)
    const isNativeAndroidWebView =
      typeof navigator !== 'undefined' &&
      (navigator.userAgent.includes('EarnFlowApp') ||
        window.location.hostname === 'appassets.earnflow.in' ||
        Boolean((window as any).isEarnFlowApp) ||
        Boolean((window as any).isNativeApp));

    try {
      for (const store of [window.sessionStorage, window.localStorage]) {
        for (const k of Object.keys(store)) {
          if (k.startsWith('earnflow_view_mode')) {
            store.removeItem(k);
          }
        }
      }
    } catch { }
    const registerServiceWorker = () => {
      if (isNativeAndroidWebView || !('serviceWorker' in navigator)) return;
      navigator.serviceWorker
        .register('/sw.js', { updateViaCache: 'none' })
        .then((registration) => {
          console.log('[PWA] Service Worker registered with scope:', registration.scope);
          registration.update().catch(() => {});
          registration.onupdatefound = () => {
            const installingWorker = registration.installing;
            if (installingWorker) {
              installingWorker.onstatechange = () => {
                if (installingWorker.state === 'installed' && navigator.serviceWorker.controller) {
                  console.log('[PWA] New content available; activating update.');
                }
              };
            }
          };
        })
        .catch((error) => {
          console.error('[PWA] Service Worker registration failed:', error);
        });
    };

    let attachedLoadListener = false;
    if ('serviceWorker' in navigator) {
      if (document.readyState === 'complete') {
        registerServiceWorker();
      } else {
        attachedLoadListener = true;
        window.addEventListener('load', registerServiceWorker, { once: true });
      }
    }

    // 5. Listen for beforeinstallprompt event (Chrome, Edge, Android)
    // Only prevent default browser mini-infobar when storing prompt for our custom Install PWA UI.
    const handleBeforeInstallPrompt = (e: Event) => {
      if (checkStandalone()) {
        setIsInstalled(true);
        setIsInstallable(false);
        return;
      }
      e.preventDefault();
      console.log('[PWA] beforeinstallprompt event captured');
      try {
        localStorage.removeItem('earnflow_pwa_installed');
      } catch {}
      deferredPromptRef.current = e as BeforeInstallPromptEvent;
      setHasNativePrompt(true);
      setIsInstalled(false);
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
      deferredPromptRef.current = null;
      isPromptingRef.current = false;
      setHasNativePrompt(false);
      setIsInstalled(true);
      setIsInstallable(false);
      setShowInstallModal(false);
    };

    window.addEventListener('appinstalled', handleAppInstalled);

    // 7. Watch display-mode standalone changes live
    const handleDisplayModeChange = (ev: MediaQueryListEvent) => {
      if (ev.matches) {
        deferredPromptRef.current = null;
        isPromptingRef.current = false;
        setHasNativePrompt(false);
        setIsInstalled(true);
        setIsInstallable(false);
        setShowInstallModal(false);
        try {
          localStorage.setItem('earnflow_pwa_installed', '1');
        } catch {}
      }
    };
    standaloneQuery?.addEventListener?.('change', handleDisplayModeChange);
    minimalUiQuery?.addEventListener?.('change', handleDisplayModeChange);

    return () => {
      if (attachedLoadListener) {
        window.removeEventListener('load', registerServiceWorker);
      }
      window.removeEventListener('beforeinstallprompt', handleBeforeInstallPrompt);
      window.removeEventListener('appinstalled', handleAppInstalled);
      standaloneQuery?.removeEventListener?.('change', handleDisplayModeChange);
      minimalUiQuery?.removeEventListener?.('change', handleDisplayModeChange);
    };
  }, []);

  const triggerInstall = useCallback(async (): Promise<'accepted' | 'dismissed' | 'fallback' | 'unavailable'> => {
    if (isInstalled) {
      return 'unavailable';
    }

    const promptEvent = deferredPromptRef.current;
    if (promptEvent && !isPromptingRef.current) {
      isPromptingRef.current = true;
      // Consume and clear stored reference immediately so prompt() cannot be called twice
      deferredPromptRef.current = null;
      setHasNativePrompt(false);

      try {
        await promptEvent.prompt();
        const choiceResult = await promptEvent.userChoice;
        console.log('[PWA] User choice:', choiceResult.outcome);

        if (choiceResult.outcome === 'accepted') {
          try {
            localStorage.setItem('earnflow_pwa_installed', '1');
            localStorage.removeItem('earnflow_pwa_banner_dismissed');
          } catch {}
          setIsInstalled(true);
          setIsInstallable(false);
          setShowInstallModal(false);
          return 'accepted';
        }

        // Dismissed: do NOT mark installed; allow manual guidance or future beforeinstallprompt
        setIsInstalled(false);
        setIsInstallable(true);
        return 'dismissed';
      } catch (err) {
        console.error('[PWA] Error triggering install prompt:', err);
        setShowInstallModal(true);
        return 'fallback';
      } finally {
        isPromptingRef.current = false;
      }
    }

    if (!isPromptingRef.current) {
      setShowInstallModal(true);
      return 'fallback';
    }
    return 'unavailable';
  }, [isInstalled]);

  const dismissBanner = useCallback((): void => {
    setBannerDismissed(true);
    try {
      localStorage.setItem('earnflow_pwa_banner_dismissed', Date.now().toString());
    } catch {}
  }, []);

  return (
    <PwaContext.Provider
      value={{
        isInstallable,
        isInstalled,
        isIOS,
        hasNativePrompt,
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

