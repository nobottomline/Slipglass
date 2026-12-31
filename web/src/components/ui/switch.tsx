import * as Primitive from '@radix-ui/react-switch'
import type { ComponentProps } from 'react'
import { cn } from '../../lib/cn'

export function Switch({ className, ...props }: ComponentProps<typeof Primitive.Root>) {
  return <Primitive.Root className={cn('inline-flex h-[18px] w-8 shrink-0 items-center rounded-full bg-edge p-0.5 ' +
    'transition-[background-color] duration-150 data-[state=checked]:bg-solid disabled:opacity-45', className)} {...props}>
    <Primitive.Thumb className={'size-3.5 rounded-full bg-white shadow-control transition-[translate] duration-150 ease-snap ' +
      'data-[state=checked]:translate-x-3.5 data-[state=checked]:bg-on-solid'} />
  </Primitive.Root>
}
