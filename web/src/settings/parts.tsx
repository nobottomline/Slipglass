import type { LucideIcon } from 'lucide-react'
import type { ReactNode } from 'react'
import { cn } from '../lib/cn'

// A sheet of related settings.
export const Group = ({ children, className, testId }: { children: ReactNode; className?: string; testId?: string }) =>
  <div data-testid={testId} className={cn('rounded-[14px] bg-sheet px-3.5 py-1 shadow-lift', className)}>{children}</div>

const tones = { warn: 'text-warn', accent: 'text-accent-ink' }

export function Row({ icon: Icon, title, detail, tone, children, htmlFor }: {
  icon?: LucideIcon
  title: string
  detail?: ReactNode
  tone?: keyof typeof tones
  children?: ReactNode
  htmlFor?: string
}) {
  const Title = htmlFor ? 'label' : 'div'
  return <div className="flex min-h-[52px] items-center gap-3 py-2">
    {Icon && <Icon size={17} strokeWidth={1.75} className="shrink-0 text-faint" aria-hidden />}
    <div className="min-w-0 flex-1">
      <Title htmlFor={htmlFor} className="block font-[540]">{title}</Title>
      {detail && <div className={cn('text-sm text-pretty', tone ? tones[tone] : 'text-soft')}>{detail}</div>}
    </div>
    {children && <div className="flex min-w-0 shrink-0 items-center gap-1.5">{children}</div>}
  </div>
}

// Label in a fixed column, control filling the rest.
export const Field = ({ label, htmlFor, detail, children }: { label: string; htmlFor?: string; detail?: string; children: ReactNode }) =>
  <div className="grid min-h-[50px] grid-cols-[76px_minmax(0,1fr)] items-center gap-x-2.5 py-[9px]">
    {htmlFor ? <label htmlFor={htmlFor} className="font-[540]">{label}</label> : <span className="font-[540]">{label}</span>}
    <div className="flex min-w-0 items-center gap-2">{children}</div>
    {detail && <div className="col-start-2 mt-1.5 text-sm text-pretty text-warn">{detail}</div>}
  </div>

export const Note = ({ children, className }: { children: ReactNode; className?: string }) =>
  <p className={cn('px-3.5 text-sm text-pretty text-soft', className)}>{children}</p>
