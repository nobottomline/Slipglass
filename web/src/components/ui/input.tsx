import type { ComponentProps } from 'react'
import { cn } from '../../lib/cn'

const field = 'w-full min-w-0 rounded-[9px] bg-well text-base text-ink shadow-rim select-text transition-[box-shadow] duration-120 ' +
  'focus:shadow-[inset_0_0_0_1.5px_var(--color-accent)] disabled:opacity-45'

export const Input = ({ className, ...props }: ComponentProps<'input'>) =>
  <input spellCheck={false} autoComplete="off" autoCorrect="off" autoCapitalize="off"
    className={cn(field, 'h-8 px-2.5', className)} {...props} />

export const Textarea = ({ className, ...props }: ComponentProps<'textarea'>) =>
  <textarea className={cn(field, 'resize-none px-2.5 py-2', className)} {...props} />
