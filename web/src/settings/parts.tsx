import type { LucideIcon } from 'lucide-react'
import type { ReactNode } from 'react'
import { cn } from '../lib/cn'

// A macOS settings group. Dividers start where the text does.
export const Group = ({ children, className }: { children: ReactNode; className?: string }) =>
  <div className={cn('rounded-[10px] border border-line bg-raised', className)}>{children}</div>

export function Row({ icon: Icon, title, detail, tone, children, htmlFor }: {
  icon?: LucideIcon
  title: string
  detail?: ReactNode
  tone?: 'warn' | 'accent'
  children?: ReactNode
  htmlFor?: string
}) {
  const Title = htmlFor ? 'label' : 'div'
  return <div className="group/row flex pl-3">
    {Icon && <Icon size={17} strokeWidth={1.75} className="mt-[13px] mr-3 shrink-0 text-accent" aria-hidden />}
    <div className="flex min-h-[46px] min-w-0 flex-1 items-center gap-3 border-t border-line py-2 pr-3 group-first/row:border-0">
      <div className="min-w-0 flex-1">
        <Title htmlFor={htmlFor} className="block font-medium">{title}</Title>
        {detail && <div className={cn('text-sm text-pretty',
          tone === 'warn' ? 'text-warn' : tone === 'accent' ? 'text-accent' : 'text-soft')}>{detail}</div>}
      </div>
      {children && <div className="flex shrink-0 items-center gap-1.5">{children}</div>}
    </div>
  </div>
}

// Label in a fixed column, control filling the rest.
export const Field = ({ label, htmlFor, children }: { label: string; htmlFor: string; children: ReactNode }) =>
  <div className="flex items-center gap-2 px-3 py-[5px] first:pt-3 last:pb-3">
    <label htmlFor={htmlFor} className="w-[62px] shrink-0 font-medium">{label}</label>
    <div className="flex min-w-0 flex-1 items-center gap-1.5">{children}</div>
  </div>

export const Note = ({ children, className }: { children: ReactNode; className?: string }) =>
  <p className={cn('px-1 text-sm text-pretty text-soft', className)}>{children}</p>
