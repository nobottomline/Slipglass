import * as Switch from '@radix-ui/react-switch'
import { FolderOpen, X } from 'lucide-react'
import { useEffect, useId, useState, type ReactNode } from 'react'
import { IconAction, Keys, Segments, Select } from './controls'

const SECTIONS = ['General', 'Models', 'Course', 'Shortcuts', 'Privacy'] as const
type Section = typeof SECTIONS[number]

const options = (...labels: string[]) => labels.map(label => ({ value: label, label }))

export function Settings({ onClose, onNote }: { onClose: () => void; onNote: (text: string) => void }) {
  const [section, setSection] = useState<Section>('General')
  const [prefs, setPrefs] = useState({
    capture: 'Active window', call: 'Discord', skip: false, icon: 'Always',
    provider: 'codex' as 'codex' | 'api', model: 'gpt-6.3-astra', effort: 'High', search: true,
    base: 'https://api.openai.com/v1', key: '', apiModel: 'gpt-6.3-astra',
    folder: true, shield: true, when: 'While Zoom is open',
  })
  const set = (patch: Partial<typeof prefs>) => setPrefs(current => ({ ...current, ...patch }))

  return <div className="cv-settings">
    <nav aria-label="Settings sections">
      {SECTIONS.map(name => <button key={name} type="button" aria-current={name === section ? 'page' : undefined}
        onClick={() => setSection(name)}>{name}</button>)}
    </nav>
    <main className="cv-pane" key={section} tabIndex={-1}>
      <header><h2>{section}</h2><IconAction icon={X} label="Close settings" keys="⌘W" onClick={onClose} /></header>

      {section === 'General' && <>
        <Row title="Screen access" detail="Allowed. LumaKey can read the window you ask about.">
          <button type="button" className="cv-button" onClick={() => onNote('System Settings would open at Screen & System Audio Recording.')}>Open…</button>
        </Row>
        <Row title="Capture" detail="What ⌥A sends with your question.">
          <Select label="Capture" value={prefs.capture} onChange={capture => set({ capture })} options={options('Active window', 'Display under pointer')} />
        </Row>
        <Row title="Call audio" detail="The app ⌥S records. Your microphone stays off.">
          <Select label="Call audio" value={prefs.call} onChange={call => set({ call })} options={options('Discord', 'Zoom')} />
        </Row>
        <Row title="Start recording immediately" detail="Skips the confirmation. Get consent first.">
          <Toggle label="Start recording immediately" checked={prefs.skip} onChange={skip => set({ skip })} />
        </Row>
        <Row title="Menu bar icon" detail="With the icon hidden, ⌥Z still opens the panel.">
          <Select label="Menu bar icon" value={prefs.icon} onChange={icon => set({ icon })} options={options('Always', 'Hidden with Zoom', 'Never')} />
        </Row>
      </>}

      {section === 'Models' && <>
        <Segments label="Provider" className="cv-provider" value={prefs.provider} onChange={provider => set({ provider })}
          options={[{ value: 'codex', label: 'Codex subscription' }, { value: 'api', label: 'Custom API' }]} />
        {prefs.provider === 'codex' ? <>
          <Row title="Account" detail="Signed in with ChatGPT through the Codex CLI."><span className="cv-value">Connected</span></Row>
          <Row title="Model"><Field label="Model" value={prefs.model} onChange={model => set({ model })} /></Row>
          <Row title="Reasoning" detail="Higher levels take longer to answer.">
            <Select label="Reasoning" value={prefs.effort} onChange={effort => set({ effort })} options={options('Low', 'Medium', 'High', 'Extra high', 'Max')} />
          </Row>
          <Row title="Web search" detail="Lets answers cite public pages.">
            <Toggle label="Web search" checked={prefs.search} onChange={search => set({ search })} />
          </Row>
        </> : <>
          <Row title="Base URL"><Field label="Base URL" type="url" value={prefs.base} onChange={base => set({ base })} /></Row>
          <Row title="API key" detail="Kept in Keychain on this Mac.">
            <Field label="API key" type="password" placeholder="Paste a key" value={prefs.key} onChange={key => set({ key })} />
          </Row>
          <Row title="Model" detail="Any model this endpoint offers."><Field label="Model" value={prefs.apiModel} onChange={apiModel => set({ apiModel })} /></Row>
        </>}
      </>}

      {section === 'Course' && <>
        <Row title={prefs.folder ? 'Algebra' : 'No course folder'}
          detail={prefs.folder ? '12 files, 184 pages. Every new ledger opens this folder.' : 'Choose a folder and the ledger will cite its pages.'}
          icon={<FolderOpen size={18} strokeWidth={1.5} aria-hidden />}>
          {prefs.folder
            ? <button type="button" className="cv-button" onClick={() => set({ folder: false })}>Remove</button>
            : <button type="button" className="cv-button" onClick={() => set({ folder: true })}>Choose…</button>}
        </Row>
        <p className="cv-aside">LumaKey indexes PDFs, Markdown and text files on this Mac for each new ledger. The sheet doesn’t use this folder.</p>
        <p className="cv-aside">Your provider can request file names, excerpts and full pages. Web searches can include details from these files.</p>
      </>}

      {section === 'Shortcuts' && <Shortcuts />}

      {section === 'Privacy' && <>
        <ShieldView on={prefs.shield} />
        <Row title="Sharing compatibility" detail="Keeps LumaKey out of a shared Zoom or browser screen.">
          <Toggle label="Sharing compatibility" checked={prefs.shield} onChange={shield => set({ shield })} />
        </Row>
        <Row title="When" detail="Browser calls need Always." disabled={!prefs.shield}>
          <Select label="When" value={prefs.when} onChange={when => set({ when })} options={options('While Zoom is open', 'Always')} />
        </Row>
        <p className="cv-aside">In Zoom, also turn on “Use Mac System Picker for screen sharing”.</p>
      </>}
    </main>
  </div>
}

function Row({ title, detail, icon, disabled, children }: { title: string; detail?: string; icon?: ReactNode; disabled?: boolean; children: ReactNode }) {
  return <div className="cv-row" inert={disabled} data-disabled={disabled || undefined}>
    {icon}
    <div className="cv-row-text"><h3>{title}</h3>{detail && <p>{detail}</p>}</div>
    <div className="cv-row-control">{children}</div>
  </div>
}

function Toggle({ label, checked, onChange }: { label: string; checked: boolean; onChange: (checked: boolean) => void }) {
  return <Switch.Root className="cv-switch" aria-label={label} checked={checked} onCheckedChange={onChange}><Switch.Thumb /></Switch.Root>
}

function Field({ label, value, onChange, type = 'text', placeholder }: {
  label: string
  value: string
  onChange: (value: string) => void
  type?: string
  placeholder?: string
}) {
  return <input className="cv-field" aria-label={label} type={type} value={value} placeholder={placeholder} spellCheck={false}
    autoComplete="off" onChange={event => onChange(event.target.value)} />
}

const DEFAULTS = [
  { id: 'screen', title: 'Ask about the screen', combo: '⌥A' },
  { id: 'call', title: 'Record the call', combo: '⌥S' },
  { id: 'panel', title: 'Show or hide the panel', combo: '⌥Z' },
]

function read(event: KeyboardEvent) {
  const key = /^(?:Key|Digit)(.)$/.exec(event.code)?.[1] ?? (event.code === 'Space' ? '␣' : null)
  const mods = (event.ctrlKey ? '⌃' : '') + (event.altKey ? '⌥' : '') + (event.shiftKey ? '⇧' : '') + (event.metaKey ? '⌘' : '')
  return { key, mods, combo: mods + (key ?? '') }
}

function Shortcuts() {
  const [items, setItems] = useState(DEFAULTS)
  const [listening, setListening] = useState<string | null>(null)
  const [error, setError] = useState('')
  const [heard, setHeard] = useState<string | null>(null)
  const hint = useId()

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      const { key, mods, combo } = read(event)
      if (!listening) {
        const match = items.find(item => item.combo === combo)
        if (!match) return
        event.preventDefault()
        setHeard(match.id)
        return
      }
      if (event.key === 'Tab') return
      event.preventDefault()
      event.stopPropagation()
      if (event.key === 'Escape') { setListening(null); setError(''); return }
      if (!key) return
      const taken = items.find(item => item.combo === combo && item.id !== listening)
      if (!/[⌃⌥⌘]/.test(mods)) return setError('Add ⌃, ⌥ or ⌘ to the key.')
      if (taken) return setError(`${combo} is already used for “${taken.title}”.`)
      setItems(items.map(item => item.id === listening ? { ...item, combo } : item))
      setListening(null)
      setError('')
      setHeard(null)
    }
    window.addEventListener('keydown', onKey, true)
    return () => window.removeEventListener('keydown', onKey, true)
  }, [items, listening])

  return <>
    {items.map(item => {
      const recording = listening === item.id
      return <div key={item.id} className="cv-row">
        <div className="cv-row-text">
          <h3>{item.title}</h3>
          <p id={hint + item.id} role="status" data-tone={recording && error ? 'error' : heard === item.id && !recording ? 'good' : undefined}>
            {recording ? error || 'Type the new shortcut. Esc cancels.' : heard === item.id ? 'Received. This shortcut works.' : 'Press it now to test it.'}
          </p>
        </div>
        <div className="cv-row-control">
          <button type="button" className="cv-recorder" data-listening={recording || undefined} aria-describedby={hint + item.id}
            aria-label={recording ? 'Type the new shortcut' : `Change ${item.title}, now ${item.combo}`}
            onClick={() => { setListening(recording ? null : item.id); setError('') }}
            onBlur={() => { if (recording) { setListening(null); setError('') } }}>
            {recording ? <span>Type keys</span> : <Keys combo={item.combo} />}
          </button>
        </div>
      </div>
    })}
    <p className="cv-aside">Click a shortcut to change it. If a test does nothing, another app may be holding those keys.</p>
  </>
}

/** Two views of one desktop. The right one is what a call receives. */
function ShieldView({ on }: { on: boolean }) {
  const desktop = (panel: 'solid' | 'none' | 'maybe') => <svg viewBox="0 0 160 92" aria-hidden>
    <rect className="cv-shield-desk" x="0.5" y="0.5" width="159" height="91" rx="5" />
    <path className="cv-shield-window" d="M14 16h84v60H14z" />
    <path className="cv-shield-text" d="M24 30h46M24 40h60M24 50h54M24 60h34" />
    {panel !== 'none' && <rect className="cv-shield-panel" data-maybe={panel === 'maybe' || undefined} x="88" y="26" width="58" height="52" rx="4" />}
  </svg>
  return <div className="cv-shield" role="img" aria-label={on ? 'You see the panel. The call doesn’t.' : 'You see the panel. A shared Zoom screen may show it too.'}>
    <figure>{desktop('solid')}<figcaption>You see</figcaption></figure>
    <figure>{desktop(on ? 'none' : 'maybe')}<figcaption>{on ? 'The call sees' : 'The call may see'}</figcaption></figure>
  </div>
}
