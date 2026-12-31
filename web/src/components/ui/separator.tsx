import * as Primitive from '@radix-ui/react-separator'
import { cn } from '../../lib/cn'

export function Separator({ className, orientation = 'horizontal' }: { className?: string; orientation?: 'horizontal' | 'vertical' }) {
  return <Primitive.Root decorative orientation={orientation}
    className={cn('shrink-0 bg-line', orientation === 'horizontal' ? 'h-px w-full' : 'h-4 w-px', className)} />
}
