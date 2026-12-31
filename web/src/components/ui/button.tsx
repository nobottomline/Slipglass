import { Slot } from '@radix-ui/react-slot'
import { cva, type VariantProps } from 'class-variance-authority'
import type { ComponentProps } from 'react'
import { cn } from '../../lib/cn'

const button = cva(
  'press inline-flex shrink-0 items-center justify-center gap-1.5 whitespace-nowrap font-medium select-none ' +
  'disabled:pointer-events-none [&_svg]:shrink-0',
  {
    variants: {
      variant: {
        primary: 'bg-solid text-on-solid hover:bg-solid-hover active:bg-solid-hover active:brightness-[0.94] disabled:bg-press disabled:text-faint',
        outline: 'border border-edge bg-raised text-ink shadow-control hover:bg-fill active:bg-press active:shadow-none disabled:opacity-45 disabled:shadow-none',
        ghost: 'text-soft hover:bg-hover hover:text-ink active:bg-press active:text-ink disabled:opacity-40 ' +
          'aria-pressed:bg-accent-fill aria-pressed:text-accent aria-expanded:bg-hover aria-expanded:text-ink',
        tint: 'bg-accent-fill text-accent hover:bg-solid hover:text-on-solid active:bg-solid-hover active:text-on-solid disabled:bg-press disabled:text-faint',
        danger: 'border border-edge bg-raised text-live shadow-control hover:bg-live-fill active:bg-live-fill active:shadow-none disabled:opacity-45',
        dangerSolid: 'bg-live text-surface hover:opacity-90 active:opacity-80',
        link: 'text-accent underline decoration-accent/40 underline-offset-3 hover:decoration-accent active:opacity-75',
      },
      size: {
        sm: 'h-6 rounded-[6px] px-2 text-sm',
        md: 'h-7 rounded-[7px] px-2.5 text-base',
        lg: 'h-8 rounded-[8px] px-3.5 text-base',
        icon: 'size-7 rounded-[7px]',
        iconSm: 'size-6 rounded-[6px]',
        bare: '',
      },
    },
    defaultVariants: { variant: 'outline', size: 'md' },
  },
)

export interface ButtonProps extends ComponentProps<'button'>, VariantProps<typeof button> {
  asChild?: boolean
}

export function Button({ className, variant, size, asChild, type = 'button', ...props }: ButtonProps) {
  const Component = asChild ? Slot : 'button'
  return <Component type={asChild ? undefined : type} className={cn(button({ variant, size }), className)} {...props} />
}
