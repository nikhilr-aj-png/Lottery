import { useEffect, type MutableRefObject } from 'react';

/**
 * Locks background document scrolling cleanly on mobile/touch/desktop browsers
 * while an overlay drawer is active, preserving and restoring the exact scrollY
 * unless a route/tab navigation explicitly requests resetting scroll to top.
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

    const scrollY = window.scrollY || window.pageYOffset || 0;
    const { body, documentElement } = document;

    const prevBodyOverflow = body.style.overflow;
    const prevBodyPosition = body.style.position;
    const prevBodyTop = body.style.top;
    const prevBodyLeft = body.style.left;
    const prevBodyRight = body.style.right;
    const prevBodyWidth = body.style.width;
    const prevHtmlOverflow = documentElement.style.overflow;

    documentElement.style.overflow = 'hidden';
    body.style.overflow = 'hidden';
    body.style.position = 'fixed';
    body.style.top = `-${scrollY}px`;
    body.style.left = '0';
    body.style.right = '0';
    body.style.width = '100%';

    return () => {
      documentElement.style.overflow = prevHtmlOverflow;
      body.style.overflow = prevBodyOverflow;
      body.style.position = prevBodyPosition;
      body.style.top = prevBodyTop;
      body.style.left = prevBodyLeft;
      body.style.right = prevBodyRight;
      body.style.width = prevBodyWidth;

      if (resetToTopOnUnlockRef?.current) {
        resetToTopOnUnlockRef.current = false;
        window.scrollTo({ top: 0, left: 0, behavior: 'instant' });
      } else {
        window.scrollTo({ top: scrollY, left: 0, behavior: 'instant' });
      }
    };
  }, [isLocked, resetToTopOnUnlockRef]);
}
