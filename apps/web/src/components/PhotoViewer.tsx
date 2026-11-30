// A picture, opened big over the page. Tap outside it, press Esc or Close to go back.
// Profile pictures are stored at 512 px (api.ts uploadPhoto), so this shows the file as it is.
import { useEffect, useRef, type ReactNode } from 'react'

export function PhotoViewer({ src, caption, open, onClose, children }: {
  src: string; caption?: string; open: boolean; onClose: () => void; children?: ReactNode
}) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const d = ref.current
    if (!d) return
    if (open && !d.open) d.showModal()
    if (!open && d.open) d.close()
  }, [open])
  return (
    <dialog ref={ref} className="photo-viewer" aria-label={caption ?? 'Photo'} onClose={onClose}
      onClick={(e) => { if (e.target === e.currentTarget) onClose() }}>
      {open && <img src={src} alt={caption ?? ''} />}
      <div className="row" style={{ marginTop: 10 }}>
        {caption && <b className="grow">{caption}</b>}
        {children}
        <button className="btn" style={{ minHeight: 40 }} onClick={onClose} autoFocus>Close</button>
      </div>
    </dialog>
  )
}
