// Out-of-the-way About page: what this is, how we handle data, terms, and required credits.
import { Link, useNavigate } from 'react-router-dom'
import { BackIcon } from '../components/Icons'
import { Title } from '../components/Street'

export function About() {
  const nav = useNavigate()
  return (
    <main className="page no-tabs" style={{ fontSize: 15 }}>
      <button className="link-btn row" style={{ textDecoration: 'none', alignSelf: 'flex-start' }} onClick={() => (history.length > 1 ? nav(-1) : nav('/'))}>
        <BackIcon size={18} />Back
      </button>
      <Title size="lg">About</Title>
      <p style={{ margin: 0 }}><b>LotDaze</b> (working name) helps riders set up lot days, ride outs and wrench nights — and run them
        in a way that keeps lots open and gets the sport taken seriously. Alpha version {__APP_VERSION__}.</p>

      <h2 className="label">How we handle your stuff</h2>
      <ul style={{ margin: 0, paddingLeft: 20 }} className="stack">
        <li>Riders see your handle, never your email.</li>
        <li>Your phone’s location is only used when you tap “Use my location”, rounded to your town first, and never saved.</li>
        <li>Exact spots are shown only to the riders a host allows, and only after the reveal time.</li>
        <li>Event chats go read-only after the event, disappear a day or so later, and are deleted for good after 30 days.</li>
        <li>Public numbers (headcounts, incidents) are totals only, and you can opt out on your profile.</li>
      </ul>

      <h2 className="label">Terms, short version</h2>
      <ul style={{ margin: 0, paddingLeft: 20 }} className="stack">
        <li>18+ only. You ride at your own risk — LotDaze doesn’t organize, supervise or insure anything.</li>
        <li>Respect lots, hosts, neighbors and each other. Don’t post spots publicly.</li>
        <li>Harassment, threats or illegal stuff gets reported and removed.</li>
      </ul>

      <h2 className="label">Credits</h2>
      <ul style={{ margin: 0, paddingLeft: 20 }} className="stack small">
        <li>Place data © <a href="https://www.geonames.org/" target="_blank" rel="noopener">GeoNames</a>,
          licensed <a href="https://creativecommons.org/licenses/by/4.0/" target="_blank" rel="noopener">CC BY 4.0</a>.</li>
        <li>Fonts: Sedgwick Ave Display and Saira Stencil One (SIL Open Font License 1.1), Permanent Marker (Apache License 2.0).</li>
        <li>Route maps: <a href="https://openfreemap.org" target="_blank" rel="noopener">OpenFreeMap</a> ·
          © <a href="https://openmaptiles.org" target="_blank" rel="noopener">OpenMapTiles</a> ·
          data © <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">OpenStreetMap contributors</a>.
          Drawn with MapLibre GL (BSD). Directions open in your own maps app.</li>
      </ul>
      <Link to="/" className="tiny muted">Home</Link>
    </main>
  )
}
