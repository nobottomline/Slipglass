import * as Primitive from '@radix-ui/react-tabs'
import type { ComponentProps } from 'react'
import { cn } from '../../lib/cn'

export const Tabs = Primitive.Root
export const TabsContent = Primitive.Content
export const TabsPrimitiveList = Primitive.List
export const TabsPrimitiveTrigger = Primitive.Trigger

// Segmented control.
export function TabsList({ className, ...props }: ComponentProps<typeof Primitive.List>) {
  return <Primitive.List className={cn('inline-flex h-7 items-stretch gap-0.5 rounded-[8px] bg-press p-0.5', className)} {...props} />
}

export function TabsTrigger({ className, ...props }: ComponentProps<typeof Primitive.Trigger>) {
  return <Primitive.Trigger className={cn('inline-flex shrink-0 grow items-center justify-center gap-1.5 rounded-[6px] px-2.5 text-sm ' +
    'font-medium whitespace-nowrap text-soft transition-[background-color,color] duration-120 hover:text-ink ' +
    'aria-disabled:opacity-45 aria-disabled:hover:text-soft data-[state=active]:bg-raised data-[state=active]:text-ink data-[state=active]:shadow-control', className)} {...props} />
}
