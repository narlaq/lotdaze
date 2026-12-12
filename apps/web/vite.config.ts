/// <reference types="vitest/config" />
import { defineConfig, loadEnv } from 'vite'
import react from '@vitejs/plugin-react'
import { VitePWA } from 'vite-plugin-pwa'
import pkg from './package.json' with { type: 'json' }

// Installable app (PWA): add to home screen on iPhone/Android, opens full-screen like a native app.
export default defineConfig(({ mode, command }) => {
  // Fail the build loudly if the Supabase settings are missing, instead of shipping a blank page.
  const env = { ...loadEnv(mode, process.cwd(), 'VITE_'), ...process.env }
  if (command === 'build' && (!env.VITE_SUPABASE_URL || !env.VITE_SUPABASE_ANON_KEY)) {
    throw new Error('VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY must be set as BUILD variables (Cloudflare: Settings → Build → Variables and secrets).')
  }
  return {
  // Version + the commit Cloudflare built (Workers Builds sets WORKERS_CI_COMMIT_SHA), so tester feedback says which build it was.
  define: { __APP_VERSION__: JSON.stringify(pkg.version + (process.env.WORKERS_CI_COMMIT_SHA ? `+${process.env.WORKERS_CI_COMMIT_SHA.slice(0, 7)}` : '')) },
  plugins: [
    react(),
    VitePWA({
      registerType: 'autoUpdate',
      includeAssets: ['fonts/*.woff2', 'icon.svg', 'apple-touch-icon.png'],
      manifest: {
        name: 'LotDaze',
        short_name: 'LotDaze',
        description: 'Lot days, ride outs and wrench nights with your people. Done right.',
        theme_color: '#121314',
        background_color: '#121314',
        display: 'standalone',
        start_url: '/',
        icons: [
          { src: 'icon-192.png', sizes: '192x192', type: 'image/png' },
          { src: 'icon-512.png', sizes: '512x512', type: 'image/png' },
          { src: 'icon-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' }
        ]
      },
      workbox: {
        // Never cache API calls: messages and locations must always come fresh from the server.
        // Worker paths (washer photos, uploads) are real server responses, never the app shell.
        navigateFallbackDenylist: [/^\/auth\//, /^\/api\//, /^\/washers\//],
        // The map code (~1 MB) only loads when a route is on screen; don't make every install download it.
        globIgnores: ['**/RouteMap-*'],
        // Notifications: public/push-sw.js shows them and opens the chat when tapped (docs/notifications.md).
        importScripts: ['/push-sw.js'],
        runtimeCaching: []
      }
    })
  ],
  test: { environment: 'node', include: ['src/**/*.test.ts', 'worker/**/*.test.ts'] }
}
})
