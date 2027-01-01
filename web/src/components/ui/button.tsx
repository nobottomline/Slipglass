import { Slot } from '@radix-ui/react-slot'
import { cva, type VariantProps } from 'class-variance-authority'
import type { ComponentProps } from 'react'
import { cn } from '../../lib/cn'

const button = cva(
  'press inline-flex shrink-0 items-center justify-center gap-1.5 whitespace-nowrap font-[540] select-none ' +
  'disabled:pointer-events-none [&_svg]:shrink-0',
  {
    variants: {
      variant: {
        primary: 'bg-solid text-on-solid hover:bg-solid-hover active:bg-solid-press disabled:bg-hover disabled:text-faint',
        ink: 'bg-ink text-sheet hover:opacity-90 active:opacity-80 disabled:bg-hover disabled:text-faint',
        soft: 'bg-hover text-ink hover:bg-press active:bg-edge disabled:opacity-45',
        ghost: 'text-soft hover:bg-hover hover:text-ink active:bg-press active:text-ink disabled:opacity-40 ' +
          'aria-pressed:bg-accent-fill aria-pressed:text-accent-ink aria-expanded:bg-hover aria-expanded:text-ink',
        tint: 'bg-accent-fill text-accent-ink hover:bg-accent-press active:bg-accent-press active:text-ink disabled:bg-hover disabled:text-faint',
        danger: 'bg-live-fill text-live hover:bg-live/20 active:bg-live/30 disabled:bg-hover disabled:text-faint',
        dangerSolid: 'bg-live text-sheet hover:opacity-90 active:opacity-80',
        link: 'text-accent-ink underline decoration-accent/40 underline-offset-3 hover:decoration-accent active:opacity-75',
      },
      size: {
        sm: 'h-6 rounded-[12px] px-2.5 text-sm',
        md: 'h-7 rounded-[14px] px-3 text-base',
        lg: 'h-[34px] rounded-[17px] px-4 text-base',
        icon: 'size-[30px] rounded-[10px]',
        iconSm: 'size-[26px] rounded-[9px]',
        bare: '',
      },
    },
    defaultVariants: { variant: 'soft', size: 'md' },
  },
)

export interface ButtonProps extends ComponentProps<'button'>, VariantProps<typeof button> {
  asChild?: boolean
}

export function Button({ className, variant, size, asChild, type = 'button', ...props }: ButtonProps) {
  const Component = asChild ? Slot : 'button'
  return <Component type={asChild ? undefined : type} className={cn(button({ variant, size }), className)} {...props} />
}
