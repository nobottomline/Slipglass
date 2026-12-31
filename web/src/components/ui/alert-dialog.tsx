import * as Primitive from '@radix-ui/react-alert-dialog'
import type { ReactNode } from 'react'
import { cn } from '../../lib/cn'
import { Button, type ButtonProps } from './button'

export const AlertDialog = Primitive.Root
export const AlertDialogTrigger = Primitive.Trigger

// Laid out like a macOS alert: narrow, centered text, full-width buttons.
export function AlertDialogContent({ title, description, children }: {
  title: string
  description?: string
  children: ReactNode
}) {
  return <Primitive.Portal>
    <Primitive.Overlay data-pop="" className={'fixed inset-0 z-40 bg-black/30 data-[state=open]:animate-fade-in ' +
      'data-[state=closed]:opacity-0'} />
    <Primitive.Content data-pop="" aria-describedby={description ? undefined : ''}
      className={'fixed inset-0 z-50 m-auto h-fit w-[272px] max-w-[calc(100vw-32px)] rounded-[20px] bg-float p-4 text-center ' +
        'shadow-pop outline-none data-[state=open]:animate-pop-in data-[state=closed]:animate-pop-out'}>
      <Primitive.Title className="text-lg font-semibold tracking-[-0.01em]">{title}</Primitive.Title>
      {description && <Primitive.Description className="mt-1.5 text-sm text-pretty text-soft">{description}</Primitive.Description>}
      <div className="mt-4 flex flex-col gap-1.5">{children}</div>
    </Primitive.Content>
  </Primitive.Portal>
}

export const AlertDialogAction = ({ className, ...props }: ButtonProps) =>
  <Primitive.Action asChild><Button size="lg" className={cn('w-full', className)} {...props} /></Primitive.Action>

export const AlertDialogCancel = ({ className, ...props }: ButtonProps) =>
  <Primitive.Cancel asChild><Button size="lg" className={cn('w-full', className)} {...props} /></Primitive.Cancel>
