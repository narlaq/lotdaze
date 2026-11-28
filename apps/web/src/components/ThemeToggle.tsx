import { useTheme } from '../lib/theme'
import { MoonIcon, SunIcon } from './Icons'

export function ThemeToggle() {
  const { resolved, toggle } = useTheme()
  return (
    <button className="icon-btn" onClick={toggle} aria-label={resolved === 'dark' ? 'Switch to light theme' : 'Switch to dark theme'}>
      {resolved === 'dark' ? <SunIcon size={20} /> : <MoonIcon size={20} />}
    </button>
  )
}
