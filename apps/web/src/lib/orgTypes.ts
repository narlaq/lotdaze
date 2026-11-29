// What each crew type means. Shown as cards when creating or editing one (wording approved by Lucas 2026-11-29).
export type OrgType = 'crew' | 'club' | 'org' | 'shop' | 'promoter'

export const ORG_TYPES: { value: OrgType; label: string; blurb: string }[] = [
  { value: 'crew', label: 'Crew', blurb: 'A tight group that rides together, usually under 50 riders. Your lot day regulars.' },
  { value: 'club', label: 'Club', blurb: 'A bigger group built around a purpose: a riding style, a cause, a region. Usually has officers and a way of doing things.' },
  { value: 'org', label: 'Org', blurb: 'More hosting collective than riding group. Think projects like Proper BoltStack; clothing, gear, and swag brands; or multi-state networks. Hosts events; crews and clubs can roll up under it.' },
  { value: 'shop', label: 'Shop', blurb: 'A business riders come through: a parts or repair shop, a dealer, a garage. Hosts bike nights and wrench nights for its regulars.' },
  { value: 'promoter', label: 'Promoter', blurb: 'Puts on the bigger shows: stunt comps, meets, festivals. Runs events more than it rides as a group.' }
]

export const orgTypeLabel = (t?: string | null) => ORG_TYPES.find((x) => x.value === t)?.label ?? (t ? t[0].toUpperCase() + t.slice(1) : 'Crew')

export const JOIN_POLICIES = [
  { value: 'request', label: 'Ask to join', blurb: 'Riders ask; an admin approves.' },
  { value: 'open', label: 'Anyone can join', blurb: 'Riders who can find it join right away.' },
  { value: 'invite_only', label: 'Invite only', blurb: 'Only riders an admin invites.' }
] as const
