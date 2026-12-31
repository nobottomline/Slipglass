import { AudioLines, CornerDownLeft, Mic, Scan, X } from 'lucide-react'
import { useLayoutEffect, useRef } from 'react'
import type { Shot } from './content'
import { IconAction, Segments } from './controls'
import { ShotArt } from './shots'

export type Target = 'sheet' | 'ledger'

export function Composer({ index, draft, onDraft, shots, onRemoveShot, onSend, onScreen, onCall, onMic, target, onTarget, choose, placeholder }: {
  index: string
  draft: string
  onDraft: (text: string) => void
  shots: Shot[]
  onRemoveShot: (index: number) => void
  onSend: () => void
  onScreen: () => void
  onCall: () => void
  onMic: () => void
  target: Target
  onTarget: (target: Target) => void
  choose: boolean
  placeholder: string
}) {
  const field = useRef<HTMLTextAreaElement>(null)
  // The line grows only when the text wraps.
  useLayoutEffect(() => {
    const el = field.current
    if (!el) return
    el.style.height = '0'
    el.style.height = `${Math.min(el.scrollHeight, 112)}px`
  }, [draft, choose])

  return <form className="cv-composer" onSubmit={event => { event.preventDefault(); onSend() }}>
    {shots.length > 0 && <div className="cv-drafts">
      {shots.map((shot, i) => <span key={i} className="cv-draft-shot">
        <span className="cv-thumb"><ShotArt shot={shot} label={`Attached image ${i + 1}`} /></span>
        <button type="button" aria-label={`Remove image ${i + 1}`} onClick={() => onRemoveShot(i)}><X size={12} strokeWidth={2} aria-hidden /></button>
      </span>)}
    </div>}
    <span className="cv-folio" aria-hidden>{index}</span>
    <div className="cv-line">
      {choose && <Segments label="Ask in" value={target} onChange={value => { onTarget(value); field.current?.focus() }}
        options={[{ value: 'sheet', label: 'Sheet' }, { value: 'ledger', label: 'Ledger' }]} />}
      <textarea ref={field} rows={1} value={draft} placeholder={placeholder} aria-label={placeholder}
        onChange={event => onDraft(event.target.value)}
        onKeyDown={event => {
          if (event.key !== 'Enter' || event.shiftKey || event.nativeEvent.isComposing) return
          event.preventDefault()
          onSend()
        }} />
      <div className="cv-line-tools">
        <IconAction icon={Scan} label="Capture the window" keys="⌥A" onClick={onScreen} />
        <IconAction icon={AudioLines} label="Record the call" keys="⌥S" onClick={onCall} />
        <IconAction icon={Mic} label="Dictate" onClick={onMic} />
        <button type="submit" className="cv-icon cv-send" aria-label="Send" data-tip="Send  ↩" disabled={!draft.trim() && !shots.length}>
          <CornerDownLeft size={15} strokeWidth={1.7} aria-hidden />
        </button>
      </div>
    </div>
  </form>
}
