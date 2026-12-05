import { useEffect, type MutableRefObject } from 'react';

/**
 * Locks background document scrolling cleanly on mobile/touch/desktop browsers
 * while an overlay drawer is active without collapsing root html height
 * or forcing full-page fixed body relayout inside Android WebView.
 */
export function useDocumentScrollLock(
  isLocked: boolean,
  resetToTopOnUnlockRef?: MutableRefObject<boolean>
): void {
  useEffect(() => {
    if (!isLocked || typeof window === 'undefined' || typeof document === 'undefined') {
      return;
    }

    if (resetToTopOnUnlockRef) {
      resetToTopOnUnlockRef.current = false;
    }

    const { body, documentElement } = document;

    const prevHtmlOverflow = documentElement.style.overflow;
    const prevHtmlOverscroll = documentElement.style.overscrollBehavior;
    const prevBodyOverflow = body.style.overflow;
    const prevBodyOverscroll = body.style.overscrollBehavior;

    documentElement.style.overflow = 'hidden';
    documentElement.style.overscrollBehavior = 'none';
    body.style.overflow = 'hidden';
    body.style.overscrollBehavior = 'none';

    return () => {
      documentElement.style.overflow = prevHtmlOverflow;
      documentElement.style.overscrollBehavior = prevHtmlOverscroll;
      body.style.overflow = prevBodyOverflow;
      body.style.overscrollBehavior = prevBodyOverscroll;

      if (resetToTopOnUnlockRef?.current) {
        resetToTopOnUnlockRef.current = false;
        window.scrollTo({ top: 0, left: 0, behavior: 'instant' });
      }
    };
  }, [isLocked, resetToTopOnUnlockRef]);
}
