import { Check, Copy } from 'lucide-react'
import { useCopied } from '../lib/hooks'
import { cn } from '../lib/cn'
import { Button } from './ui/button'
import { Tooltip } from './ui/tooltip'

export function CopyButton({ label, onCopy, className, dense }: {
  label: string
  onCopy: () => Promise<boolean>
  className?: string
  dense?: boolean
}) {
  const [copied, mark] = useCopied()
  const icon = 'col-start-1 row-start-1 transition-[opacity,scale] duration-150 ease-snap'
  return <Tooltip label={copied ? 'Copied' : label}>
    <Button variant="ghost" size={dense ? 'iconSm' : 'icon'} aria-label={copied ? 'Copied' : label}
      className={cn(className, copied && 'copied')}
      onClick={async () => { if (await onCopy() === true) mark() }}>
      <span className="grid place-items-center" aria-hidden>
        <Copy size={dense ? 14 : 15} strokeWidth={1.75} className={cn(icon, copied && 'scale-75 opacity-0')} />
        <Check size={dense ? 14 : 15} strokeWidth={1.75} className={cn(icon, 'text-accent', !copied && 'scale-75 opacity-0')} />
      </span>
    </Button>
  </Tooltip>
}
