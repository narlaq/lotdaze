// Profile picture if the rider has one, otherwise their initials. `path` is rider.avatar_url
// (a path in the public `avatars` bucket — see api.ts avatarSrc).
// Tap a picture to see it bigger (PhotoViewer). Pass viewable={false} where the avatar sits inside
// another button.
import { useState } from 'react'
import { avatarSrc } from '../lib/api'
import { initials } from '../lib/format'
import { PhotoViewer } from './PhotoViewer'

export function Avatar({ handle, path, size = 'sm', viewable = true }: {
  handle?: string | null; path?: string | null; size?: 'sm' | 'md' | 'lg'; viewable?: boolean
}) {
  const [open, setOpen] = useState(false)
  const src = avatarSrc(path)
  const face = (
    <span className={`avatar${size === 'md' ? '' : ` ${size}`}`} aria-hidden={!src}>
      {src ? <img src={src} alt={handle ? `@${handle}` : ''} loading="lazy" /> : initials(handle)}
    </span>
  )
  if (!src || !viewable) return face
  return (
    <>
      <button type="button" className="avatar-btn" onClick={(e) => { e.stopPropagation(); setOpen(true) }}
        aria-label={handle ? `See @${handle}'s picture` : 'See picture'}>{face}</button>
      <PhotoViewer src={src} caption={handle ? `@${handle}` : undefined} open={open} onClose={() => setOpen(false)} />
    </>
  )
}
