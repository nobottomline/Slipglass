import {
  AudioLines, ClipboardPaste, CornerDownLeft, FolderSearch, History, Mic, ScanLine, Settings2, Shield, ShieldCheck, ShieldOff,
  Square, SquarePen, X, type LucideIcon,
} from 'lucide-react'
import { useEffect, useId, useLayoutEffect, useState, type KeyboardEvent, type RefObject } from 'react'
import { EffortGauge, IconButton, Keys } from './parts'
import { EFFORTS, activeModel, shieldLabel, useApp, type CommandId, type Pane } from './state'

interface Item {
  id: CommandId | 'ask'
  label: string
  detail?: string
  icon: LucideIcon
  keys?: string[]
  group: 'Actions' | 'Recent' | ''
}

function useItems(place: 'launcher' | 'palette'): Item[] {
  const { config, draft } = useApp()
  const text = draft.text.trim()
  const all: Item[] = [
    { id: 'capture', label: 'Capture active window', icon: ScanLine, keys: config.shortcuts.capture, group: 'Actions' },
    { id: 'paste', label: 'Paste screenshot', icon: ClipboardPaste, keys: ['⌘', 'V'], group: 'Actions' },
    { id: 'call', label: 'Listen to call audio', detail: config.callApp, icon: AudioLines, keys: config.shortcuts.call, group: 'Actions' },
    { id: 'folder', label: 'Search course folder', detail: config.folder ?? 'Not set', icon: FolderSearch, keys: ['⌘', 'R'], group: 'Actions' },
    ...(place === 'launcher' ? [
      { id: 'recent-roots', label: 'Roots of 2x² − 5x − 3 = 0', detail: 'Quick', icon: History, group: 'Recent' },
      { id: 'recent-check', label: 'Roots against the course rules', detail: 'Research', icon: History, group: 'Recent' },
    ] satisfies Item[] : [
      { id: 'dictate', label: 'Dictate a question', icon: Mic, group: 'Actions' },
      { id: 'new', label: 'New question', icon: SquarePen, keys: ['⌘', 'N'], group: 'Actions' },
      { id: 'settings', label: 'Open Settings', icon: Settings2, keys: ['⌘', ','], group: 'Actions' },
    ] satisfies Item[]),
  ]
  const words = text.toLowerCase().split(/\s+/)
  const found = text ? all.filter(item => words.every(word => `${item.label} ${item.detail ?? ''}`.toLowerCase().includes(word))) : all
  const ask: Item | null = text || draft.image
    ? { id: 'ask', label: text || `Solve ${draft.image!.label}`, icon: CornerDownLeft, keys: ['↩'], group: '' } : null
  return ask ? [ask, ...found] : found
}

function useCommandList(place: 'launcher' | 'palette', onAsk: () => void, onRun?: () => void) {
  const { run, draft, setDraft } = useApp()
  const id = useId()
  const items = useItems(place)
  const [index, setIndex] = useState(0)
  useEffect(() => setIndex(0), [draft.text, draft.image])
  const current = Math.min(index, items.length - 1)
  const pick = (item: Item | undefined) => {
    if (!item) return
    if (item.id === 'ask') return onAsk()
    onRun?.()
    // The text was a search for this command, not a question.
    setDraft({ text: '' })
    run(item.id)
  }
  // Returns true when the key was used.
  const onKey = (event: KeyboardEvent) => {
    if (event.nativeEvent.isComposing) return false
    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
      if (!items.length) return false
      setIndex((current + (event.key === 'ArrowDown' ? 1 : items.length - 1)) % items.length)
    } else if (event.key === 'Enter' && !event.shiftKey) pick(items[current])
    else return false
    event.preventDefault()
    return true
  }
  const list = <div className="commands" role="listbox" id={id} aria-label="Commands">
    {items.map((item, position) => {
      const Icon = item.icon
      return <div key={item.id} role="presentation">
        {item.group && item.group !== items[position - 1]?.group && <div className="commands-group" role="presentation">{item.group}</div>}
        <div role="option" id={id + position} className="command" aria-selected={position === current}
          onPointerMove={() => setIndex(position)} onPointerDown={event => event.preventDefault()} onClick={() => pick(item)}>
          <Icon size={16} strokeWidth={1.6} aria-hidden />
          <span className="command-label">{item.label}</span>
          {item.detail && <span className="command-detail">{item.detail}</span>}
          {item.keys && <Keys keys={item.keys} />}
        </div>
      </div>
    })}
  </div>
  const aria = {
    role: 'combobox', 'aria-expanded': true, 'aria-controls': id, 'aria-autocomplete': 'list',
    'aria-activedescendant': items.length ? id + current : undefined,
  } as const
  return { list, onKey, aria }
}

function DraftImage() {
  const { draft, setDraft } = useApp()
  if (!draft.image) return null
  return <span className="pill">
    <Thumb />{draft.image.label}
    <button type="button" aria-label={`Remove ${draft.image.label}`} onClick={() => setDraft({ image: null })}>
      <X size={11} strokeWidth={2.25} aria-hidden />
    </button>
  </span>
}

export function Thumb() {
  return <svg className="thumb" width="18" height="13" viewBox="0 0 18 13" aria-hidden>
    <rect width="18" height="13" rx="1.5" /><path d="M3 4h7M3 6.75h12M3 9.25h9" />
  </svg>
}

export function Launcher({ field, onAsk, onShield }: { field: RefObject<HTMLInputElement | null>; onAsk: () => void; onShield: () => void }) {
  const { config, draft, setDraft, root } = useApp()
  const { list, onKey, aria } = useCommandList('launcher', onAsk)
  useEffect(() => {
    const soloMode = document.querySelectorAll('[data-testid^="concept-frame-"]').length <= 1
    if (soloMode || root?.contains(document.activeElement)) field.current?.focus({ preventScroll: true })
  }, [field, root])
  const ShieldIcon = { always: ShieldCheck, zoom: Shield, off: ShieldOff }[config.shield]
  const ready = !!draft.text.trim() || !!draft.image
  return <div className="launcher">
    <div className="launcher-input">
      <DraftImage />
      <input ref={field} value={draft.text} aria-label="Ask or run an action" autoComplete="off" spellCheck={false}
        placeholder={draft.image ? 'Add a question, or press Return' : 'Ask anything or run an action…'}
        onChange={event => setDraft({ text: event.target.value })}
        onKeyDown={event => {
          if (event.key === 'Backspace' && !draft.text && draft.image) setDraft({ image: null })
          onKey(event)
        }} {...aria} />
      <button type="button" className="send" data-ready={ready || undefined} aria-label="Ask" disabled={!ready} onClick={onAsk}>
        <CornerDownLeft size={14} strokeWidth={2} aria-hidden />
      </button>
    </div>
    <div className="launcher-list">{list}</div>
    <footer className="status-bar">
      <span className="status-model">
        <EffortGauge effort={config.effort} />
        <span className="mono">{activeModel(config)}</span>
        <span className="status-effort">{EFFORTS.find(item => item.value === config.effort)!.label}</span>
      </span>
      <button type="button" className="status-shield" data-shield={config.shield} onClick={onShield}>
        <ShieldIcon size={13} strokeWidth={1.9} aria-hidden />{shieldLabel(config.shield)}
      </button>
    </footer>
  </div>
}

// One dock for the whole window. In Split it talks to whichever pane has the signal line.
export function Dock({ field, target, split, busy, palette, onPalette, onTarget, onAsk, onStop }: {
  field: RefObject<HTMLTextAreaElement | null>
  target: Pane
  split: boolean
  busy: boolean
  palette: boolean
  onPalette: (open: boolean) => void
  onTarget: () => void
  onAsk: () => void
  onStop: () => void
}) {
  const { draft, setDraft, run } = useApp()
  const { list, onKey, aria } = useCommandList('palette', () => { onPalette(false); onAsk() }, () => onPalette(false))
  useLayoutEffect(() => {
    const element = field.current!
    element.style.height = 'auto'
    if (element.scrollHeight) element.style.height = Math.min(element.scrollHeight, 100) + 'px'
  }, [draft.text, field])
  const ready = !!draft.text.trim() || !!draft.image
  const name = target === 'quick' ? 'Quick' : 'Research'
  return <div className="dock" onBlur={event => {
    if (palette && !event.currentTarget.contains(event.relatedTarget)) onPalette(false)
  }}>
    {palette && <div className="palette">{list}</div>}
    {split && <button type="button" className="target" onClick={onTarget} aria-label={`Asking ${name}. Switch pane`} title="Switch pane">{name}</button>}
    {!split && <span className="dock-tools">
      <IconButton icon={ScanLine} label="Capture active window" size={16} onClick={() => run('capture')} />
      <IconButton icon={AudioLines} label="Listen to call audio" size={16} onClick={() => run('call')} />
    </span>}
    <DraftImage />
    <textarea ref={field} rows={1} value={draft.text} aria-label={`Ask ${name}`}
      placeholder={palette ? 'Run an action…' : target === 'research' ? 'Ask about your files…' : 'Ask a follow-up…'}
      onChange={event => setDraft({ text: event.target.value })}
      onKeyDown={event => {
        if (event.key === 'Escape' && palette) {
          event.preventDefault()
          return onPalette(false)
        }
        if (palette && onKey(event)) return
        if (event.key === 'Backspace' && !draft.text && draft.image) setDraft({ image: null })
        if (event.key !== 'Enter' || event.shiftKey || event.nativeEvent.isComposing) return
        event.preventDefault()
        if (ready && !busy) onAsk()
      }} {...(palette ? aria : {})} />
    <button type="button" className="palette-key" aria-label="Actions (⌘K)" title="Actions" aria-expanded={palette}
      onPointerDown={event => event.preventDefault()}
      onClick={() => { onPalette(!palette); field.current?.focus({ preventScroll: true }) }}>
      <Keys keys={['⌘', 'K']} />
    </button>
    {busy
      ? <button type="button" className="send" data-ready aria-label="Stop (Esc)" title="Stop (Esc)" onClick={onStop}>
        <Square size={10} fill="currentColor" strokeWidth={0} aria-hidden />
      </button>
      : <button type="button" className="send" data-ready={ready || undefined} aria-label="Send" disabled={!ready} onClick={onAsk}>
        <CornerDownLeft size={14} strokeWidth={2} aria-hidden />
      </button>}
  </div>
}
