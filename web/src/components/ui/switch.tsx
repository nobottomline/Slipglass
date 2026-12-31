import * as Primitive from '@radix-ui/react-switch'
import type { ComponentProps } from 'react'
import { cn } from '../../lib/cn'

export function Switch({ className, ...props }: ComponentProps<typeof Primitive.Root>) {
  return <Primitive.Root className={cn('press inline-flex h-[22px] w-[38px] shrink-0 items-center rounded-full bg-edge p-0.5 ' +
    'active:opacity-80 data-[state=checked]:bg-solid disabled:opacity-45', className)} {...props}>
    <Primitive.Thumb className={'size-[18px] rounded-full bg-white shadow-[0_1px_2px_#00000040] transition-[translate] duration-200 ease-sheet ' +
      'data-[state=checked]:translate-x-4'} />
  </Primitive.Root>
}
