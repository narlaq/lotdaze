// Crew / club / org — what each type means. Shown when creating or editing one.
// (The database also allows 'shop' and 'promoter'; the app doesn't offer them yet.)
export type OrgType = 'crew' | 'club' | 'org'

export const ORG_TYPES: { value: OrgType; label: string; blurb: string }[] = [
  { value: 'crew', label: 'Crew', blurb: 'A tight group that rides together, usually under 50 riders. Your lot day regulars.' },
  { value: 'club', label: 'Club', blurb: 'A bigger group built around a purpose: a riding style, a cause, a region. Usually has officers and a way of doing things.' },
  { value: 'org',  label: 'Org',  blurb: 'More hosting collective than riding group: projects like Proper BoltStack, clothing and swag brands, or multi-state networks. Hosts events; crews and clubs can roll up under it.' }
]

export const orgTypeLabel = (t?: string | null) => ORG_TYPES.find((x) => x.value === t)?.label ?? (t ? t[0].toUpperCase() + t.slice(1) : 'Crew')

export const JOIN_POLICIES = [
  { value: 'request', label: 'Ask to join', blurb: 'Riders ask; an admin approves.' },
  { value: 'open', label: 'Anyone can join', blurb: 'Riders who can find it join right away.' },
  { value: 'invite_only', label: 'Invite only', blurb: 'Only riders an admin invites.' }
] as const
