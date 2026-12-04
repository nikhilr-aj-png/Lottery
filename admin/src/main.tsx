import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './admin.css';
import AdminApp from './AdminApp';

const rootElement = document.getElementById('root');
if (rootElement) {
  createRoot(rootElement).render(
    <StrictMode>
      <AdminApp />
    </StrictMode>
  );
}
