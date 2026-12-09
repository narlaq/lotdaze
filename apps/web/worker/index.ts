// The LotDaze Worker. Almost everything is the static app (./dist, served by Cloudflare straight
// from the assets). The Worker code only runs for the paths in wrangler.jsonc "run_worker_first":
//   /api/washer-photo  upload a washer photo (into R2)
//   /washers/*         read a washer photo (from R2)
//   /api/places        address search as you type (worker/places.ts)
// Anything else that reaches here goes back to the static app.
import { handlePlaces, type PlacesEnv } from './places'
import { handleWasherUpload, serveWasherPhoto, type Env as WasherEnv } from './washers'

type Env = WasherEnv & PlacesEnv

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url)
    if (url.pathname === '/api/washer-photo') return handleWasherUpload(request, env)
    if (url.pathname === '/api/places') return handlePlaces(request, env)
    if (url.pathname.startsWith('/washers/')) return serveWasherPhoto(request, decodeURIComponent(url.pathname.slice('/washers/'.length)), env)
    if (url.pathname.startsWith('/api/')) return new Response('Not found', { status: 404 })
    return env.ASSETS.fetch(request)
  }
}
