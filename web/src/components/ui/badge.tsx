import type { ComponentProps } from 'react'
import { cn } from '../../lib/cn'

const tones = {
  neutral: 'bg-fill text-soft',
  accent: 'bg-accent-fill text-accent',
  warn: 'bg-warn-fill text-warn',
}

export function Badge({ tone = 'neutral', className, ...props }: ComponentProps<'span'> & { tone?: keyof typeof tones }) {
  return <span className={cn('inline-flex h-[18px] shrink-0 items-center gap-1 rounded-[5px] px-1.5 text-xs font-medium whitespace-nowrap ' +
    'tabular-nums', tones[tone], className)} {...props} />
}
