// A washer drawn in its vibe's color, with the accomplishment's list number beside it.
// The vibe colors come from the Proper BoltStack list (pbs.vibe.color). Dark colors (Grit is
// near-black) get a light rim so they still read on the dark theme.
export function WasherIcon({ color, size = 40, title }: { color?: string | null; size?: number; title?: string }) {
  const c = color ?? 'var(--soft)'
  return (
    <svg width={size} height={size} viewBox="0 0 40 40" role={title ? 'img' : undefined} aria-label={title} aria-hidden={!title}
      style={{ flex: 'none' }}>
      <circle cx="20" cy="20" r="18" fill={c} stroke="var(--ink)" strokeOpacity=".35" strokeWidth="1.5" />
      <circle cx="20" cy="20" r="13" fill="none" stroke="#fff" strokeOpacity=".18" strokeWidth="1.2" />
      <circle cx="20" cy="20" r="7.5" fill="var(--ground)" stroke="var(--ink)" strokeOpacity=".35" strokeWidth="1.5" />
    </svg>
  )
}

/** "#7" — the permanent list number; nothing if the accomplishment hasn't been numbered. */
export const listNo = (n?: number | null) => (n ? `#${n}` : '')
