import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { App } from './App';
import './index.css';

const root = document.getElementById('root');
if (!root) throw new Error('#root non trovato');
createRoot(root).render(
  <StrictMode>
    <App page={document.documentElement.dataset['page'] === 'developers' ? 'developers' : 'home'} />
  </StrictMode>,
);
