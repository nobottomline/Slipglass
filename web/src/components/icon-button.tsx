import type { LucideIcon } from 'lucide-react'
import { cn } from '../lib/cn'
import { Button, type ButtonProps } from './ui/button'
import { Tooltip } from './ui/tooltip'

interface IconButtonProps extends ButtonProps {
  icon: LucideIcon
  label: string
  keys?: string
  iconClass?: string
  tip?: 'top' | 'bottom'
  dense?: boolean
  badge?: boolean
}

export function IconButton({ icon: Icon, label, keys, iconClass, tip, dense, badge, className, ...props }: IconButtonProps) {
  return <Tooltip label={label} keys={keys} side={tip}>
    <Button variant="ghost" size={dense ? 'iconSm' : 'icon'} aria-label={label} className={cn(badge && 'relative', className)} {...props}>
      <Icon size={dense ? 14 : 16} strokeWidth={1.75} className={cn(iconClass)} aria-hidden />
      {badge && <span aria-hidden data-testid="update-dot"
        className="pointer-events-none absolute top-[5px] right-[5px] size-[6px] rounded-full bg-accent ring-[1.5px] ring-[var(--surface)]" />}
    </Button>
  </Tooltip>
}
