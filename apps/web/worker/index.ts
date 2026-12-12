// The LotDaze Worker. Almost everything is the static app (./dist, served by Cloudflare straight
// from the assets). The Worker code only runs for the paths in wrangler.jsonc "run_worker_first":
//   /api/washer-photo  upload a washer photo (into R2)
//   /washers/*         read a washer photo (from R2)
//   /api/places        address search as you type (worker/places.ts)
//   /api/push/key      the public key for turning notifications on (worker/push.ts)
//   /api/push/send     the database hands over notifications to deliver (worker/push.ts)
// Anything else that reaches here goes back to the static app.
import { handlePlaces, type PlacesEnv } from './places'
import { handlePushKey, handlePushSend, type PushEnv } from './push'
import { handleWasherUpload, serveWasherPhoto, type Env as WasherEnv } from './washers'

type Env = WasherEnv & PlacesEnv & PushEnv

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url)
    if (url.pathname === '/api/washer-photo') return handleWasherUpload(request, env)
    if (url.pathname === '/api/places') return handlePlaces(request, env)
    if (url.pathname === '/api/push/key') return handlePushKey(env)
    if (url.pathname === '/api/push/send') return handlePushSend(request, env)
    if (url.pathname.startsWith('/washers/')) return serveWasherPhoto(request, decodeURIComponent(url.pathname.slice('/washers/'.length)), env)
    if (url.pathname.startsWith('/api/')) return new Response('Not found', { status: 404 })
    return env.ASSETS.fetch(request)
  }
}
