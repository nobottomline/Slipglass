import { ArrowUp, Check } from 'lucide-react'
import { cn } from '../lib/cn'
import { Spinner } from './spinner'
import { Button } from './ui/button'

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
  return <div className="shrink-0 px-3 pb-3 motion-safe:animate-fade-in" data-testid="recording" role="group" aria-label="Recording">
    {caption && <p className="px-1 pb-2 text-sm text-pretty text-soft">{caption}</p>}
    <div className={cn('flex items-center gap-2 rounded-[13px] border p-[5px] pl-3',
      recording ? 'border-live/40 bg-live-fill' : 'border-edge bg-raised')}>
      {recording
        ? <span className="mx-[3px] size-2 shrink-0 animate-live rounded-full bg-live" aria-hidden />
        : <Spinner className="text-soft" />}
      <span className={cn('tabular-nums', recording ? 'shrink-0 font-medium text-live' : 'min-w-0 truncate text-soft')} role="timer">{timer}</span>
      {recording && <span className="min-w-0 truncate text-soft">{source}</span>}
      <span className="flex-1" />
      <Button variant="ghost" className="h-[30px] rounded-[8px]" aria-label="Cancel recording" onClick={onCancel}>Cancel</Button>
      {/* Kept in place while the recorder connects so Cancel does not move under the pointer. */}
      <Button variant="primary" className="h-[30px] rounded-[8px]" disabled={!ready} onClick={onFinish}>
        <Icon size={15} strokeWidth={2} aria-hidden />{action}
      </Button>
    </div>
  </div>
}
