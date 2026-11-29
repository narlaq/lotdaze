// Radio cards: one choice per card with a short explanation (used for crew type and join rules).
export function Choices<T extends string>({ label, value, options, onChange }: {
  label: string; value: T
  options: readonly { value: T; label: string; blurb: string }[]
  onChange: (v: T) => void
}) {
  return (
    <fieldset className="choices" role="radiogroup" aria-label={label}>
      <legend className="label" style={{ margin: '0 0 6px' }}>{label}</legend>
      {options.map((o) => (
        <label key={o.value} className={`choice${value === o.value ? ' on' : ''}`}>
          <input type="radio" name={label} value={o.value} checked={value === o.value} onChange={() => onChange(o.value)} />
          <span className="grow"><b>{o.label}</b>
            <span className="small muted" style={{ display: 'block', marginTop: 2 }}>{o.blurb}</span></span>
        </label>
      ))}
    </fieldset>
  )
}
