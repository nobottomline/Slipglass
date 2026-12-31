import { ChevronLeft, ChevronRight } from 'lucide-react'
import { IconButton } from './icon-button'

export function Versions({ selected, count, locked, onMove }: {
  selected: number
  count: number
  locked: boolean
  onMove: (step: 'previous' | 'next') => void
}) {
  if (count < 2) return null
  return <div className="ml-1.5 flex items-center text-sm text-soft tabular-nums" data-testid="versions">
    <IconButton dense className="previous" icon={ChevronLeft} label="Previous version" disabled={locked || selected === 0}
      onClick={() => onMove('previous')} />
    <span className="min-w-9 text-center">{selected + 1} / {count}</span>
    <IconButton dense className="next" icon={ChevronRight} label="Next version" disabled={locked || selected === count - 1}
      onClick={() => onMove('next')} />
  </div>
}
