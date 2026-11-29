import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { App } from './App'
import { NearProvider } from './lib/near'
import { ThemeProvider } from './lib/theme'
import './styles/app.css'
import { registerSW } from 'virtual:pwa-register'

// Keep the installed app current. When a new version is deployed, the new copy downloads in the
// background and the page reloads into it — so nobody keeps running yesterday's code against
// today's database. Also checks for a new version whenever the app comes back to the screen.
registerSW({
  immediate: true,
  onRegisteredSW(_url, reg) {
    if (!reg) return
    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') reg.update() })
    setInterval(() => reg.update(), 30 * 60_000)
  }
})

const queryClient = new QueryClient({
  defaultOptions: { queries: { staleTime: 30_000, retry: 1, refetchOnWindowFocus: true } }
})

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <QueryClientProvider client={queryClient}>
      <ThemeProvider>
        <NearProvider>
          <App />
        </NearProvider>
      </ThemeProvider>
    </QueryClientProvider>
  </StrictMode>
)
