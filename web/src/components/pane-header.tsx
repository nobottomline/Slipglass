import type { ComponentProps } from 'react'
import { sendPanel } from '../lib/bridge'
import { cn } from '../lib/cn'
import { useWindowDrag } from '../lib/hooks'

export function PaneHeader({ className, ...props }: ComponentProps<'header'>) {
  const drag = useWindowDrag(sendPanel)
  return <div className="@container shrink-0"><header data-drag-region onMouseDown={drag}
    className={cn('flex h-11 items-center gap-0.5 border-b border-line bg-chrome pr-2 pl-3.5 select-none', className)}
    {...props} /></div>
}
