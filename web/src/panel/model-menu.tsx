import { ChevronDown } from 'lucide-react'
import type { QuickState } from '../bridge/types'
import { Button } from '../components/ui/button'
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger,
} from '../components/ui/dropdown-menu'
import { sendPanel } from '../lib/bridge'

export function ModelFacts({ quick }: { quick: QuickState }) {
  const facts = [
    ['Provider', quick.providerLabel],
    ['Model', quick.modelLabel],
    // An API model has no separate effort. Swift repeats the model name there.
    ...(quick.effortLabel && quick.effortLabel !== quick.modelLabel ? [['Reasoning', quick.effortLabel]] : []),
    ['Web search', quick.webSearchEnabled ? 'On' : 'Off'],
  ]
  return <dl className="px-2 py-1 text-sm">
    {facts.map(([name, value]) => <div key={name} className="flex items-baseline justify-between gap-6 py-[3px]">
      <dt className="shrink-0 text-faint">{name}</dt>
      <dd className="max-w-40 truncate text-ink">{value}</dd>
    </div>)}
  </dl>
}

export function ModelMenu({ quick }: { quick: QuickState }) {
  if (!quick.modelLabel) return null
  return <DropdownMenu>
    <DropdownMenuTrigger asChild>
      <Button variant="ghost" size="sm" className="min-w-0 shrink gap-1 rounded-[9px] px-1.5 text-sm font-normal" aria-label={`Model: ${quick.modelLabel}`}>
        <span className="truncate">{quick.modelLabel}</span>
        <ChevronDown size={12} strokeWidth={1.75} className="text-faint" aria-hidden />
      </Button>
    </DropdownMenuTrigger>
    <DropdownMenuContent align="start">
      <ModelFacts quick={quick} />
      <DropdownMenuSeparator />
      <DropdownMenuItem onSelect={() => sendPanel({ type: 'openSettings' })}>Change in Settings…</DropdownMenuItem>
    </DropdownMenuContent>
  </DropdownMenu>
}
