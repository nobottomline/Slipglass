import * as Tip from '@radix-ui/react-tooltip'
import type { ReactNode } from 'react'
import { Kbd } from './kbd'

export const TooltipProvider = ({ children }: { children: ReactNode }) =>
  <Tip.Provider delayDuration={450} skipDelayDuration={250} disableHoverableContent>{children}</Tip.Provider>

interface TooltipProps {
  // Nothing opens while the label is empty.
  label: string
  keys?: string
  side?: 'top' | 'bottom' | 'left' | 'right'
  children: ReactNode
}

// Drawn inside the page on purpose. A native `title` tooltip is its own window
// and would sit outside the panel's screen-sharing mask.
export function Tooltip({ label, keys, side = 'bottom', children }: TooltipProps) {
  return <Tip.Root>
    <Tip.Trigger asChild>{children}</Tip.Trigger>
    {label && <Tip.Portal>
      <Tip.Content side={side} sideOffset={5} collisionPadding={6} data-pop=""
        className={'pointer-events-none z-50 flex origin-(--radix-tooltip-content-transform-origin) items-center gap-2 ' +
          'rounded-[8px] bg-float px-2.5 py-1 text-sm text-ink shadow-pop select-none ' +
          'data-[state=delayed-open]:animate-pop-in data-[state=closed]:animate-pop-out'}>
        {label}{keys && <Kbd keys={keys} size="sm" />}
      </Tip.Content>
    </Tip.Portal>}
  </Tip.Root>
}
