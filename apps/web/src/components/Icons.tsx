// Simple stroke icons (inline SVG, inherit text color). No icon library to keep up with.
import type { ReactNode } from 'react'
type P = { size?: number }
const S = ({ size = 22, children }: P & { children: ReactNode }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2}
    strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">{children}</svg>
)
export const HomeIcon = (p: P) => <S {...p}><path d="M3 11l9-7 9 7v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z" /></S>
export const CrewIcon = (p: P) => <S {...p}><circle cx="9" cy="8" r="3.5" /><path d="M2.5 20c.8-3.5 3.4-5.5 6.5-5.5s5.7 2 6.5 5.5" /><path d="M16 4.6a3.5 3.5 0 0 1 0 6.8M18.5 14.8c1.6.8 2.6 2.6 3 5.2" /></S>
export const ChatIcon = (p: P) => <S {...p}><path d="M4 5h16v11H9l-5 4z" /></S>
export const MeIcon = (p: P) => <S {...p}><circle cx="12" cy="8" r="4" /><path d="M4 21c1-4 4.2-6 8-6s7 2 8 6" /></S>
export const BackIcon = (p: P) => <S {...p}><path d="M15 5l-7 7 7 7" /></S>
export const PinIcon = (p: P) => <S {...p}><path d="M12 21s-7-6.2-7-11.5a7 7 0 0 1 14 0C19 14.8 12 21 12 21z" /><circle cx="12" cy="9.5" r="2.5" /></S>
export const LockIcon = (p: P) => <S {...p}><rect x="5" y="11" width="14" height="10" rx="2" /><path d="M8 11V8a4 4 0 0 1 8 0v3" /></S>
export const NavIcon = (p: P) => <S {...p}><path d="M3 11l18-8-8 18-2-8z" /></S>
export const SendIcon = (p: P) => <S {...p}><path d="M5 12h14M13 6l6 6-6 6" /></S>
export const SunIcon = (p: P) => <S {...p}><circle cx="12" cy="12" r="4" /><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4" /></S>
export const MoonIcon = (p: P) => <S {...p}><path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z" /></S>
export const ChevronIcon = (p: P) => <S {...p}><path d="M6 9l6 6 6-6" /></S>
export const CloseIcon = (p: P) => <S {...p}><path d="M6 6l12 12M18 6L6 18" /></S>
export const PlusIcon = (p: P) => <S {...p}><path d="M12 5v14M5 12h14" /></S>
