import * as Primitive from '@radix-ui/react-tabs'
import type { ComponentProps, CSSProperties } from 'react'
import { cn } from '../../lib/cn'

export const Tabs = Primitive.Root
export const TabsContent = Primitive.Content
export const TabsPrimitiveList = Primitive.List
export const TabsPrimitiveTrigger = Primitive.Trigger

// Segmented control. The thumb needs to know which of the equal columns to sit in.
export function TabsList({ className, count, index, ...props }: ComponentProps<typeof Primitive.List> & { count: number; index: number }) {
  return <Primitive.List className={cn('segments', className)}
    style={{ '--count': count, '--index': Math.max(0, index) } as CSSProperties} {...props} />
}

export function TabsTrigger({ className, ...props }: ComponentProps<typeof Primitive.Trigger>) {
  return <Primitive.Trigger className={cn('press relative flex min-w-0 items-center justify-center gap-1.5 rounded-[12px] px-3 text-base ' +
    'font-[540] whitespace-nowrap text-soft hover:text-ink active:bg-press aria-disabled:opacity-45 aria-disabled:hover:text-soft ' +
    'aria-disabled:active:bg-transparent data-[state=active]:text-ink', className)} {...props} />
}
