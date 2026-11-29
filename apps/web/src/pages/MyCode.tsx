// "My code": a QR the other rider scans with their phone camera. It opens /add/<code> in LotDaze,
// they tap Add, and you're friends. Codes last 3 minutes (fn_my_rider_code), so a screenshot
// passed around later doesn't work. The QR is drawn on the phone — nothing is sent to a QR service.
import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import QRCode from 'qrcode'
import { BackIcon } from '../components/Icons'
import { Title } from '../components/Street'
import { useMe, useMyRiderCode } from '../lib/api'
import { errText } from '../lib/format'

export function MyCode() {
  const { data: me } = useMe()
  const code = useMyRiderCode()
  const [svg, setSvg] = useState('')
  const [now, setNow] = useState(Date.now())
  const url = code.data ? `${window.location.origin}/add/${code.data.code}` : ''

  useEffect(() => {
    if (!url) return
    QRCode.toString(url, { type: 'svg', margin: 1, errorCorrectionLevel: 'M', color: { dark: '#1B1C1E', light: '#FFFFFF' } })
      .then(setSvg).catch(() => setSvg(''))
  }, [url])
  useEffect(() => { const t = setInterval(() => setNow(Date.now()), 1000); return () => clearInterval(t) }, [])

  const left = code.data ? Math.max(0, Math.round((new Date(code.data.expires_at).getTime() - now) / 1000)) : 0
  useEffect(() => { if (code.data && left <= 0) code.refetch() }, [left, code])

  return (
    <main className="page no-tabs">
      <Link to="/people" className="row" style={{ textDecoration: 'none', fontWeight: 700, minHeight: 44 }}><BackIcon size={18} />People</Link>
      <Title size="lg">My code</Title>
      <p className="muted" style={{ margin: 0 }}>Have them point their phone camera at this. One tap and you’re friends.</p>

      <div className="card center stack" style={{ alignItems: 'center', padding: 20 }}>
        {svg
          ? <div aria-label="Your friend code" role="img" style={{ width: 'min(72vw, 300px)', background: '#fff', borderRadius: 12, padding: 8 }}
              dangerouslySetInnerHTML={{ __html: svg }} />
          : <div style={{ width: 'min(72vw, 300px)', aspectRatio: '1', display: 'grid', placeItems: 'center' }} className="muted">{code.error ? errText(code.error) : 'Making your code…'}</div>}
        <b style={{ fontSize: 20 }}>@{me?.handle}</b>
        <span className="small muted" aria-live="polite">
          {left > 0 ? `New code in ${Math.floor(left / 60)}:${String(left % 60).padStart(2, '0')}` : 'Refreshing…'} · old screenshots stop working
        </span>
      </div>

      <div className="card small">
        <b>Scanning someone else’s?</b>
        <div className="muted">Open your phone’s camera and point it at their code — it opens LotDaze to add them.</div>
      </div>
    </main>
  )
}
