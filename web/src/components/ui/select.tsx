import * as Primitive from '@radix-ui/react-select'
import { Check, ChevronsUpDown } from 'lucide-react'
import { cn } from '../../lib/cn'

interface SelectProps<T extends string> {
  value: T
  onChange: (value: T) => void
  options: { value: T; label: string; disabled?: boolean }[]
  label: string
  disabled?: boolean
  className?: string
  testId?: string
}

export function Select<T extends string>({ value, onChange, options, label, disabled, className, testId }: SelectProps<T>) {
  return <Primitive.Root value={value} onValueChange={next => onChange(next as T)} disabled={disabled}>
    <Primitive.Trigger aria-label={label} data-testid={testId}
      className={cn('press inline-flex h-7 max-w-full shrink-0 items-center justify-between gap-2 rounded-[7px] border border-edge ' +
        'bg-raised pr-1.5 pl-2.5 text-base text-ink shadow-control hover:bg-fill active:bg-press active:shadow-none disabled:opacity-45', className)}>
      <span className="truncate"><Primitive.Value /></span>
      <Primitive.Icon asChild><ChevronsUpDown size={13} strokeWidth={1.75} className="shrink-0 text-faint" /></Primitive.Icon>
    </Primitive.Trigger>
    <Primitive.Portal>
      <Primitive.Content position="popper" align="end" sideOffset={4} collisionPadding={8} data-pop=""
        className={'z-50 max-h-(--radix-select-content-available-height) min-w-(--radix-select-trigger-width) ' +
          'origin-(--radix-select-content-transform-origin) overflow-hidden rounded-[9px] bg-pop p-1 text-base shadow-pop ' +
          'data-[state=open]:animate-pop-in data-[state=closed]:animate-pop-out'}>
        <Primitive.Viewport>
          {options.map(option => <Primitive.Item key={option.value} value={option.value} disabled={option.disabled}
            className={'relative flex h-7 items-center rounded-[6px] pr-3 pl-7 whitespace-nowrap text-ink outline-none ' +
              'data-[highlighted]:bg-hover data-[disabled]:opacity-40'}>
            <Primitive.ItemIndicator className="absolute left-2 text-accent">
              <Check size={14} strokeWidth={1.75} />
            </Primitive.ItemIndicator>
            <Primitive.ItemText>{option.label}</Primitive.ItemText>
          </Primitive.Item>)}
        </Primitive.Viewport>
      </Primitive.Content>
    </Primitive.Portal>
  </Primitive.Root>
}
