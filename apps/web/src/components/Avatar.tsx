// Profile picture if the rider has one, otherwise their initials. `path` is rider.avatar_url
// (a path in the public `avatars` bucket — see api.ts avatarSrc).
import { avatarSrc } from '../lib/api'
import { initials } from '../lib/format'

export function Avatar({ handle, path, size = 'sm' }: { handle?: string | null; path?: string | null; size?: 'sm' | 'md' | 'lg' }) {
  const src = avatarSrc(path)
  return (
    <span className={`avatar${size === 'md' ? '' : ` ${size}`}`} aria-hidden={!src}>
      {src ? <img src={src} alt={handle ? `@${handle}` : ''} loading="lazy" /> : initials(handle)}
    </span>
  )
}
