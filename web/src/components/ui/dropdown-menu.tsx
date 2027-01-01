import * as Menu from '@radix-ui/react-dropdown-menu'
import type { ComponentProps } from 'react'
import { cn } from '../../lib/cn'

// Not modal: the rest of the panel stays live, and a press on the header only closes the menu.
export const DropdownMenu = (props: ComponentProps<typeof Menu.Root>) => <Menu.Root modal={false} {...props} />
export const DropdownMenuTrigger = Menu.Trigger

export function DropdownMenuContent({ className, ...props }: ComponentProps<typeof Menu.Content>) {
  return <Menu.Portal>
    <Menu.Content sideOffset={5} collisionPadding={8} data-pop=""
      className={cn('z-50 max-h-(--radix-dropdown-menu-content-available-height) min-w-44 max-w-[calc(100vw-16px)] ' +
        'origin-(--radix-dropdown-menu-content-transform-origin) overflow-y-auto rounded-[12px] bg-float p-1 text-base shadow-pop ' +
        'outline-none data-[state=open]:animate-pop-in data-[state=closed]:animate-pop-out', className)}
      {...props} />
  </Menu.Portal>
}

export function DropdownMenuItem({ className, ...props }: ComponentProps<typeof Menu.Item>) {
  return <Menu.Item className={cn('flex h-[30px] items-center gap-2 rounded-[8px] px-2 text-ink outline-none ' +
    'data-[highlighted]:bg-hover data-[disabled]:opacity-40 [&_svg]:text-faint', className)} {...props} />
}

export const DropdownMenuSeparator = () => <Menu.Separator className="mx-2 my-1 h-px bg-line" />
