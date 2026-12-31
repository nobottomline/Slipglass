import { cn } from '../../lib/cn'

const NAMES: Record<string, string> = { '⌃': 'Control', '⌥': 'Option', '⇧': 'Shift', '⌘': 'Command' }

const sizes = {
  sm: 'h-[17px] min-w-[17px] rounded-[4px] px-1 text-[10.5px] leading-none',
  md: 'h-[21px] min-w-[21px] rounded-[5px] px-1.5 text-sm leading-none',
  lg: 'h-10 min-w-10 rounded-[8px] px-2.5 text-[17px] leading-none font-medium !shadow-[0_2px_0_var(--color-edge)]',
}

// "⌃⌥F5" becomes three caps.
export function Kbd({ keys, size = 'md', className }: { keys: string; size?: keyof typeof sizes; className?: string }) {
  const caps = keys.match(/[⌃⌥⇧⌘]|[^⌃⌥⇧⌘]+/g) ?? []
  return <span className={cn('inline-flex shrink-0', size === 'lg' ? 'gap-1.5' : 'gap-[3px]')} role="img"
    aria-label={caps.map(cap => NAMES[cap] ?? cap).join(' ')}>
    {caps.map((cap, i) => <kbd key={i} aria-hidden className={cn('keycap', sizes[size], className)}>{cap}</kbd>)}
  </span>
}
