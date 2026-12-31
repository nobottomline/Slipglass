import { ArrowUp, Check } from 'lucide-react'
import type { CSSProperties } from 'react'
import { Spinner } from './spinner'
import { Button } from './ui/button'

// Uneven on purpose, so the wave does not read as a loading bar.
const PEAKS = [0.35, 0.7, 0.5, 0.95, 0.6, 0.8, 0.4, 0.65, 1, 0.55, 0.75, 0.45, 0.9, 0.6, 0.35, 0.8, 0.5, 0.7, 0.95, 0.4, 0.6, 0.85]

function Wave({ on }: { on: boolean }) {
  return <span className="wave" data-on={on || undefined} aria-hidden>
    {PEAKS.map((peak, i) => <i key={i} style={{ '--peak': peak, animationDelay: `${-(i * 0.37) % 1.9}s` } as CSSProperties} />)}
  </span>
}

export function RecordingBar({ recording, timer, source, action, ready, onCancel, onFinish, caption }: {
  recording: boolean
  timer: string
  source: string
  action: 'Send' | 'Transcribe'
  ready: boolean
  onCancel: () => void
  onFinish: () => void
  caption?: string
}) {
  const Icon = action === 'Send' ? ArrowUp : Check
  return <div className="grid gap-2.5 p-3 motion-safe:animate-fade-in" data-testid="recording" role="group" aria-label="Recording"
    style={{ '--tone': 'var(--color-live)' } as CSSProperties}>
    <div className="flex h-7 items-center gap-2.5 px-1">
      {recording
        ? <span className="mx-[2.5px] size-[9px] shrink-0 animate-live rounded-full bg-live" aria-hidden />
        : <Spinner className="text-soft" />}
      {recording && <strong className="min-w-0 truncate font-semibold">{source}</strong>}
      {recording && <Wave on />}
      {/* Never cut short: the source gives way first. */}
      <span className={recording ? 'min-w-9 shrink-0 text-right text-[15px] font-semibold tabular-nums' : 'text-soft'} role="timer">{timer}</span>
    </div>
    {caption && <p className="px-1 text-sm text-pretty text-soft">{caption}</p>}
    <div className="grid grid-cols-2 gap-2">
      <Button size="lg" aria-label="Cancel recording" onClick={onCancel}>Cancel</Button>
      {/* Kept in place while the recorder connects so Cancel does not move under the pointer. */}
      <Button size="lg" variant="primary" disabled={!ready} onClick={onFinish}>
        <Icon size={16} strokeWidth={2.25} aria-hidden />{action}
      </Button>
    </div>
  </div>
}
