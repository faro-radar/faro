import { fileURLToPath } from 'node:url';
import tailwindcss from '@tailwindcss/vite';
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';
import wasm from 'vite-plugin-wasm';
import { faroStack } from './stack-plugin.ts';

const path = (relative: string) => fileURLToPath(new URL(relative, import.meta.url));

export default defineConfig({
  // Served from https://faro-radar.github.io/faro/
  base: '/faro/',
  plugins: [react(), tailwindcss(), wasm(), faroStack()],
  resolve: {
    alias: {
      // GLSL shaders and motion constants are imported from the app itself.
      '@mobile': path('../mobile'),
    },
  },
  server: { fs: { allow: [path('../..')] } },
  build: {
    // Two pages: the product (/faro/) and how it is made (/faro/sviluppatori/).
    rollupOptions: { input: { home: 'index.html', developers: 'sviluppatori/index.html' } },
    target: 'es2022',
    sourcemap: false,
    // Keep the .wasm a real file: streamed, cacheable and measurable.
    assetsInlineLimit: (file) => (file.endsWith('.wasm') ? false : undefined),
  },
});
