import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { fileURLToPath } from 'node:url'
import { defineConfig } from 'vite'

// Development only. The app bundles are built by scripts/build.mjs because
// WKWebView cannot load ES modules from file URLs.
export default defineConfig({
  root: fileURLToPath(new URL('.', import.meta.url)),
  plugins: [
    react(),
    tailwindcss(),
    {
      name: 'open-showcase',
      configureServer(server) {
        server.middlewares.use((request, _response, next) => {
          if (request.url === '/' || request.url?.startsWith('/?')) {
            request.url = '/preview.html' + request.url.slice(1)
          } else if (request.url === '/explore' || request.url?.startsWith('/explore?')) {
            request.url = '/explore.html' + request.url.slice('/explore'.length)
          }
          next()
        })
      },
    },
  ],
  server: { host: '0.0.0.0', port: 4173, strictPort: true },
})
