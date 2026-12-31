import type { ComponentProps } from 'react'
import { sendPanel } from '../lib/bridge'
import { cn } from '../lib/cn'
import { useWindowDrag } from '../lib/hooks'

// Floats over the thread and stands in for a title bar.
export function PaneBar({ className, ...props }: ComponentProps<'header'>) {
  const drag = useWindowDrag(sendPanel)
  return <header data-drag-region onMouseDown={drag} className={cn('bar', className)} {...props} />
}
