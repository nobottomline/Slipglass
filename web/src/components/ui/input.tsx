import type { ComponentProps } from 'react'
import { cn } from '../../lib/cn'

const field = 'w-full min-w-0 rounded-[7px] border border-edge bg-raised text-base text-ink shadow-control select-text ' +
  'transition-[border-color,box-shadow] duration-120 focus:border-accent focus:shadow-[0_0_0_2px_var(--color-accent-fill)] disabled:opacity-45'

export const Input = ({ className, ...props }: ComponentProps<'input'>) =>
  <input spellCheck={false} autoComplete="off" autoCorrect="off" autoCapitalize="off"
    className={cn(field, 'h-7 px-2.5', className)} {...props} />

export const Textarea = ({ className, ...props }: ComponentProps<'textarea'>) =>
  <textarea className={cn(field, 'resize-none px-2.5 py-2', className)} {...props} />
