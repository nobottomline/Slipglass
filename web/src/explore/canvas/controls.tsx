import * as Menu from '@radix-ui/react-dropdown-menu'
import { Check, ChevronDown, type LucideIcon } from 'lucide-react'
import { createContext, use, type ReactNode } from 'react'

/** Menus open inside the concept. A native popup or tooltip is a separate macOS window and would show on a shared screen. */
export const Surface = createContext<HTMLElement | null>(null)

export function IconAction({ icon: Icon, label, keys, onClick, pressed, disabled, className = '' }: {
  icon: LucideIcon
  label: string
  keys?: string
  onClick: () => void
  pressed?: boolean
  disabled?: boolean
  className?: string
}) {
  return <button type="button" className={`cv-icon ${className}`} aria-label={label} data-tip={keys ? `${label}  ${keys}` : label}
    aria-pressed={pressed} disabled={disabled} onClick={onClick}>
    <Icon size={15} strokeWidth={1.6} aria-hidden />
  </button>
}

export function Segments<T extends string>({ label, value, options, onChange, className = '' }: {
  label: string
  value: T
  options: { value: T; label: string }[]
  onChange: (value: T) => void
  className?: string
}) {
  return <div role="group" aria-label={label} className={`cv-segments ${className}`}>
    {options.map(option => <button key={option.value} type="button" aria-pressed={option.value === value}
      onClick={() => onChange(option.value)}>{option.label}</button>)}
  </div>
}

interface Option { value: string; label: string }

export function Choices({ value, options, onChange }: { value: string; options: Option[]; onChange: (value: string) => void }) {
  return <Menu.RadioGroup value={value} onValueChange={onChange}>
    {options.map(option => <Menu.RadioItem key={option.value} value={option.value} className="cv-menu-item">
      <Menu.ItemIndicator className="cv-menu-check"><Check size={13} strokeWidth={2} aria-hidden /></Menu.ItemIndicator>{option.label}
    </Menu.RadioItem>)}
  </Menu.RadioGroup>
}

export function MenuPanel({ align = 'end', children }: { align?: 'start' | 'end'; children: ReactNode }) {
  const surface = use(Surface)
  return <Menu.Portal container={surface}>
    <Menu.Content className="cv-menu" align={align} sideOffset={4} collisionBoundary={surface} collisionPadding={8}>{children}</Menu.Content>
  </Menu.Portal>
}

export function Select({ label, value, options, onChange }: {
  label: string
  value: string
  options: Option[]
  onChange: (value: string) => void
}) {
  return <Menu.Root modal={false}>
    <Menu.Trigger className="cv-select" aria-label={`${label}: ${value}`}>
      <span>{options.find(option => option.value === value)?.label}</span><ChevronDown size={13} strokeWidth={1.75} aria-hidden />
    </Menu.Trigger>
    <MenuPanel><Choices value={value} options={options} onChange={onChange} /></MenuPanel>
  </Menu.Root>
}

export function Keys({ combo }: { combo: string }) {
  return <kbd className="cv-keys" aria-label={combo}>{[...combo].map((key, i) => <span key={i} aria-hidden>{key}</span>)}</kbd>
}

export const Command = ({ keys, children, onClick, onFocus, onBlur }: {
  keys: string
  children: ReactNode
  onClick: () => void
  onFocus?: () => void
  onBlur?: () => void
}) => <button type="button" className="cv-command" onClick={onClick} onFocus={onFocus} onBlur={onBlur} onPointerEnter={onFocus} onPointerLeave={onBlur}>
  <kbd>{keys}</kbd>{children}
</button>
