import * as Switch from '@radix-ui/react-switch'
import { FolderOpen, RotateCcw } from 'lucide-react'
import { useEffect, useRef, useState, type KeyboardEvent, type ReactNode } from 'react'
import { ModelMenu } from './rail'
import { IconButton, Segmented } from './parts'
import { DEFAULT_SHORTCUTS, EFFORTS, shieldLabel, useApp, type Shield, type ShortcutId } from './state'

const SECTIONS = [
  { id: 'privacy', label: 'Privacy' }, { id: 'model', label: 'Model' }, { id: 'shortcuts', label: 'Shortcuts' },
  { id: 'audio', label: 'Audio' }, { id: 'research', label: 'Research' },
] as const
type SectionId = typeof SECTIONS[number]['id']

function Row({ title, detail, tone, children, stack }: { title: ReactNode; detail?: ReactNode; tone?: 'warn'; children: ReactNode; stack?: boolean }) {
  return <div className="row" data-stack={stack || undefined}>
    <div className="row-label"><span>{title}</span>{detail && <small data-tone={tone}>{detail}</small>}</div>
    <div className="row-control">{children}</div>
  </div>
}

function Section({ id, title, children }: { id: SectionId; title: string; children: ReactNode }) {
  return <section data-section={id}><h2>{title}</h2><div className="card">{children}</div></section>
}

function Toggle({ label, checked, onChange }: { label: string; checked: boolean; onChange: (checked: boolean) => void }) {
  return <Switch.Root className="switch" aria-label={label} checked={checked} onCheckedChange={onChange}><Switch.Thumb /></Switch.Root>
}

// Your screen on the left, what a call sees on the right.
function ShieldDiagram({ shield }: { shield: Shield }) {
  return <svg className="shield-diagram" data-shield={shield} width="132" height="52" viewBox="0 0 132 52" aria-hidden>
    {[0, 70].map(x => <g key={x} transform={`translate(${x} 0)`}>
      <rect className="screen" x="0.5" y="0.5" width="61" height="37" rx="3" />
      <path className="lines" d="M7 9h20M7 15h15M7 21h18M7 27h11" />
      <rect className={x ? 'overlay shared' : 'overlay'} x="33.5" y="7.5" width="22" height="23" rx="2" />
    </g>)}
    <text x="31" y="49" textAnchor="middle">You</text><text x="101" y="49" textAnchor="middle">Screen share</text>
  </svg>
}

const SHIELD_DETAIL: Record<Shield, string> = {
  always: 'LumaKey stays out of screenshots, recordings and screen shares.',
  zoom: 'Kept out of screen captures while Zoom is open. Visible to them at other times.',
  off: 'Anyone you share your screen with can see LumaKey.',
}

const SHORTCUTS: { id: ShortcutId; title: string }[] = [
  { id: 'capture', title: 'Capture screen' }, { id: 'call', title: 'Record call audio' }, { id: 'toggle', title: 'Show or hide' },
]
const MODIFIERS = [['ctrlKey', '⌃'], ['altKey', '⌥'], ['shiftKey', '⇧'], ['metaKey', '⌘']] as const
const NAMED: Record<string, string> = {
  Space: 'Space', ArrowUp: '↑', ArrowDown: '↓', ArrowLeft: '←', ArrowRight: '→', Comma: ',', Period: '.', Slash: '/', Backslash: '\\',
  Semicolon: ';', Quote: '’', BracketLeft: '[', BracketRight: ']', Minus: '−', Equal: '=', Backquote: '`',
}
const held = (event: KeyboardEvent) => MODIFIERS.filter(([flag]) => event[flag]).map(([, symbol]) => symbol as string)
// Physical positions, so recording works on any keyboard layout.
const keyName = (code: string) => /^(Key|Digit)(.)$/.exec(code)?.[2] ?? (/^F\d+$/.test(code) ? code : NAMED[code])
export const pressedKeys = (event: KeyboardEvent) => {
  const key = keyName(event.code)
  return key ? [...held(event), key] : null
}
export const sameKeys = (a: string[] | null, b: string[]) => !!a && a.join() === b.join()

function Recorder({ id, title, hit }: { id: ShortcutId; title: string; hit: boolean }) {
  const { config, update } = useApp()
  const [recording, setRecording] = useState(false)
  const [live, setLive] = useState<string[]>([])
  const [problem, setProblem] = useState<string | null>(null)
  const keys = config.shortcuts[id]
  const save = (next: string[]) => update({ shortcuts: { ...config.shortcuts, [id]: next } })
  const end = () => { setRecording(false); setLive([]); setProblem(null) }
  const onKeyDown = (event: KeyboardEvent) => {
    if (!recording || event.key === 'Tab') return
    event.preventDefault()
    event.stopPropagation()
    if (event.key === 'Escape') return end()
    const next = pressedKeys(event)
    setLive(next ?? held(event))
    if (!next || event.repeat) return
    const owner = SHORTCUTS.find(item => item.id !== id && sameKeys(next, config.shortcuts[item.id]))
    if (!event.ctrlKey && !event.altKey && !event.metaKey) setProblem('Include Command, Option or Control.')
    else if (owner) setProblem(`“${owner.title}” already uses ${next.join('')}.`)
    else { save(next); end() }
  }
  return <Row title={title} tone={problem ? 'warn' : undefined} detail={problem ?? (recording ? 'Press the new keys. Esc cancels.' : undefined)}>
    {!recording && !sameKeys(keys, DEFAULT_SHORTCUTS[id])
      && <IconButton icon={RotateCcw} label={`Restore ${DEFAULT_SHORTCUTS[id].join('')}`} size={13} onClick={() => save(DEFAULT_SHORTCUTS[id])} />}
    <button type="button" className="recorder" data-recording={recording || undefined} data-hit={hit || undefined}
      aria-label={recording ? `Recording a shortcut for ${title}` : `${title}: ${keys.join(' ')}. Change`}
      onClick={event => {
        if (recording) return end()
        // WebKit does not focus a button on click, and the keys arrive only with focus.
        event.currentTarget.focus()
        setRecording(true)
      }} onBlur={end} onKeyDown={onKeyDown}
      onKeyUp={event => {
        if (!recording) return
        event.preventDefault()
        event.stopPropagation()
        setLive(held(event))
      }}>
      {recording
        ? MODIFIERS.map(([, symbol]) => <kbd key={symbol} data-down={live.includes(symbol) || undefined}>{symbol}</kbd>)
          .concat(<kbd key="key" className="recorder-slot" data-down={live.some(key => !MODIFIERS.some(([, symbol]) => symbol === key)) || undefined}>
            {live.find(key => !MODIFIERS.some(([, symbol]) => symbol === key)) ?? ''}</kbd>)
        : keys.map(key => <kbd key={key}>{key}</kbd>)}
    </button>
  </Row>
}

export function Settings({ hit }: { hit: ShortcutId | null }) {
  const { config, update, note } = useApp()
  const [active, setActive] = useState<SectionId>('privacy')
  const [apiKey, setApiKey] = useState('')
  const scroller = useRef<HTMLDivElement>(null)
  // A clicked section stays selected until the user scrolls, even when it cannot reach the top.
  const pinned = useRef(false)
  const sections = () => [...scroller.current!.querySelectorAll<HTMLElement>('[data-section]')]
  const go = (id: SectionId) => {
    pinned.current = true
    setActive(id)
    scroller.current!.scrollTop = sections().find(item => item.dataset.section === id)!.offsetTop - 16
  }
  const spy = () => {
    if (pinned.current) return
    const element = scroller.current!
    const all = sections()
    const atEnd = element.scrollTop > 0 && element.scrollTop + element.clientHeight >= element.scrollHeight - 2
    const current = atEnd ? all.at(-1)! : all.findLast(item => item.offsetTop - 40 <= element.scrollTop) ?? all[0]
    setActive(current.dataset.section as SectionId)
  }
  useEffect(() => {
    const element = scroller.current!
    const release = () => { pinned.current = false }
    for (const name of ['wheel', 'touchmove', 'pointerdown', 'keydown'] as const) element.addEventListener(name, release, { passive: true })
    return () => { for (const name of ['wheel', 'touchmove', 'pointerdown', 'keydown'] as const) element.removeEventListener(name, release) }
  }, [])

  return <div className="settings">
    <nav aria-label="Settings sections">
      {SECTIONS.map(item => <button key={item.id} type="button" aria-current={item.id === active || undefined} onClick={() => go(item.id)}>{item.label}</button>)}
    </nav>
    <div className="settings-body" ref={scroller} onScroll={spy}>
      <Section id="privacy" title="Privacy shield">
        <div className="shield">
          <ShieldDiagram shield={config.shield} />
          <div className="shield-copy" role="status"><strong>{shieldLabel(config.shield)}</strong><p>{SHIELD_DETAIL[config.shield]}</p></div>
          <Segmented label="Privacy shield" value={config.shield} onChange={shield => update({ shield })} options={[
            { value: 'always', label: 'Always' }, { value: 'zoom', label: 'Zoom auto-hide' }, { value: 'off', label: 'Off' },
          ]} />
        </div>
      </Section>
      <Section id="model" title="Model">
        <Row title="Provider">
          <Segmented label="Provider" value={config.provider} onChange={provider => update({ provider })}
            options={[{ value: 'codex', label: 'Codex' }, { value: 'api', label: 'Custom API' }]} />
        </Row>
        {config.provider === 'codex' ? <Row title="Model"><ModelMenu /></Row> : <>
          <Row title="Base URL"><input className="field" value={config.apiBase} aria-label="Base URL" spellCheck={false}
            onChange={event => update({ apiBase: event.target.value })} /></Row>
          <Row title="Model"><input className="field" value={config.apiModel} aria-label="Model" spellCheck={false} placeholder="provider/model"
            onChange={event => update({ apiModel: event.target.value })} /></Row>
          <Row title="API key" detail="Stored in Keychain"><input className="field" type="password" value={apiKey} aria-label="API key"
            autoComplete="off" placeholder="Paste a key" onChange={event => setApiKey(event.target.value)} /></Row>
        </>}
        <Row title="Reasoning">
          <Segmented label="Reasoning" value={config.effort} onChange={effort => update({ effort })}
            options={EFFORTS.map(item => ({ value: item.value, label: item.value === 'medium' ? 'Med' : item.value === 'xhigh' ? 'X-high' : item.label }))} />
        </Row>
        <Row title="Web search"><Toggle label="Web search" checked={config.webSearch} onChange={webSearch => update({ webSearch })} /></Row>
      </Section>
      <Section id="shortcuts" title="Shortcuts">
        {SHORTCUTS.map(item => <Recorder key={item.id} {...item} hit={hit === item.id} />)}
      </Section>
      <Section id="audio" title="Audio">
        <Row title="Call app">
          <Segmented label="Call app" value={config.callApp} onChange={callApp => update({ callApp })}
            options={[{ value: 'Discord', label: 'Discord' }, { value: 'Zoom', label: 'Zoom' }]} />
        </Row>
        <Row title="Ask before recording" detail="A reminder to get everyone’s consent">
          <Toggle label="Ask before recording" checked={config.askConsent} onChange={askConsent => update({ askConsent })} />
        </Row>
      </Section>
      <Section id="research" title="Research">
        <Row title="Course folder" detail={config.folder ? '12 files · 184 pages' : 'No folder selected'}>
          <button type="button" className="field-button" onClick={() => {
            update({ folder: config.folder === 'Statistics' ? 'Linear Algebra' : 'Statistics' })
            note('The app would open the folder picker here.')
          }}><FolderOpen size={14} strokeWidth={1.75} aria-hidden />{config.folder ?? 'Choose'}</button>
        </Row>
        <Row title="Instructions" stack><textarea className="field" rows={3} aria-label="Instructions" value={config.instructions}
          onChange={event => update({ instructions: event.target.value })} /></Row>
      </Section>
    </div>
  </div>
}
