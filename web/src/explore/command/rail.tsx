import * as Menu from '@radix-ui/react-dropdown-menu'
import { ArrowLeft, Check, ChevronDown, Settings2, SquarePen, X } from 'lucide-react'
import { useEffect, useState } from 'react'
import { EffortGauge, IconButton } from './parts'
import { EFFORTS, MODELS, activeModel, shortModel, useApp, type Effort } from './state'

export type Mode = 'quick' | 'research' | 'split'
export type Telemetry = { kind: 'ready' | 'working' | 'recording' | 'saved'; text?: string }

const MODES: { value: Mode; label: string }[] = [
  { value: 'quick', label: 'Quick' }, { value: 'research', label: 'Research' }, { value: 'split', label: 'Split' },
]

export function ModelMenu({ compact = false }: { compact?: boolean }) {
  const { config, update, root } = useApp()
  const effort = EFFORTS.find(item => item.value === config.effort)!
  const model = activeModel(config)
  const models = config.provider === 'codex' ? MODELS : [config.apiModel].filter(Boolean)
  return <Menu.Root modal={false}>
    <Menu.Trigger className={compact ? 'chip' : 'field-button'} aria-label={`Model ${model}, reasoning ${effort.label}`}
      title={`${model}, ${effort.label.toLowerCase()} reasoning`}>
      <span className="chip-name">{compact ? shortModel(config) : model}</span>
      {compact && <><EffortGauge effort={config.effort} /><span className="chip-effort">{effort.label}</span></>}
      <ChevronDown size={12} strokeWidth={2} aria-hidden />
    </Menu.Trigger>
    <Menu.Portal container={root}>
      <Menu.Content className="menu" align={compact ? 'start' : 'end'} sideOffset={6} collisionPadding={8} collisionBoundary={root}>
        <Menu.RadioGroup value={model} onValueChange={next => update({ model: next })}>
          <Menu.Label>Model</Menu.Label>
          {models.map(item => <Menu.RadioItem key={item} value={item}>
            <span className="mono">{item}</span><Menu.ItemIndicator><Check size={13} strokeWidth={2.25} /></Menu.ItemIndicator>
          </Menu.RadioItem>)}
        </Menu.RadioGroup>
        <Menu.Separator />
        <Menu.RadioGroup value={config.effort} onValueChange={next => update({ effort: next as Effort })}>
          <Menu.Label>Reasoning</Menu.Label>
          {EFFORTS.map(item => <Menu.RadioItem key={item.value} value={item.value}>
            <EffortGauge effort={item.value} /><span>{item.label}</span>
            <Menu.ItemIndicator><Check size={13} strokeWidth={2.25} /></Menu.ItemIndicator>
          </Menu.RadioItem>)}
        </Menu.RadioGroup>
      </Menu.Content>
    </Menu.Portal>
  </Menu.Root>
}

function Stopwatch() {
  const [seconds, setSeconds] = useState(0)
  useEffect(() => {
    const started = performance.now()
    const timer = setInterval(() => setSeconds((performance.now() - started) / 1000), 100)
    return () => clearInterval(timer)
  }, [])
  return <>{seconds.toFixed(1)} s</>
}

export function Rail({ mode, settings, locked, telemetry, onMode, onNew, onSettings, onHide }: {
  mode: Mode
  settings: boolean
  // A recording ends with Send or Cancel, never by leaving the screen.
  locked: boolean
  telemetry: Telemetry
  onMode: (mode: Mode) => void
  onNew: () => void
  onSettings: () => void
  onHide: () => void
}) {
  return <header className="rail">
    {settings
      ? <button type="button" className="back" onClick={onSettings}><ArrowLeft size={14} strokeWidth={1.75} aria-hidden />Settings</button>
      : <div className="modes" role="group" aria-label="Layout">
        {MODES.map(item => <button key={item.value} type="button" aria-pressed={item.value === mode} disabled={locked} onClick={() => onMode(item.value)}>
          {item.label}
        </button>)}
      </div>}
    {!settings && <ModelMenu compact />}
    <span className="spacer" />
    <span className="telemetry" data-kind={telemetry.kind} role="status">
      <i aria-hidden />
      <span>{telemetry.kind === 'working' ? <Stopwatch /> : telemetry.text ?? 'Ready'}</span>
    </span>
    <span className="rail-actions">
      {!settings && <IconButton icon={SquarePen} label="New question (⌘N)" className="rail-new" disabled={locked} onClick={onNew} />}
      {!settings && <IconButton icon={Settings2} label="Settings (⌘,)" disabled={locked} onClick={onSettings} />}
      <IconButton icon={X} label="Hide LumaKey (⌥Z)" onClick={onHide} />
    </span>
  </header>
}
