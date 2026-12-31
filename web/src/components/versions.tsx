import { ChevronLeft, ChevronRight } from 'lucide-react'
import { IconButton } from './icon-button'

export function Versions({ selected, count, locked, onMove }: {
  selected: number
  count: number
  locked: boolean
  onMove: (step: 'previous' | 'next') => void
}) {
  if (count < 2) return null
  return <div className="ml-1.5 flex items-center rounded-full bg-hover text-sm text-soft tabular-nums" role="group" aria-label="Answer version" data-testid="versions">
    <IconButton dense className="previous rounded-full" icon={ChevronLeft} label="Previous version" disabled={locked || selected === 0}
      onClick={() => onMove('previous')} />
    <span className="min-w-8 text-center">{selected + 1} / {count}</span>
    <IconButton dense className="next rounded-full" icon={ChevronRight} label="Next version" disabled={locked || selected === count - 1}
      onClick={() => onMove('next')} />
  </div>
}
