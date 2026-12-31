import { ArrowUp, Mic, Paperclip, Square, X } from 'lucide-react'
import { useLayoutEffect, type ReactNode, type RefObject } from 'react'
import { cn } from '../lib/cn'
import { composing } from '../lib/hooks'
import { IconButton } from './icon-button'
import { Spinner } from './spinner'
import { Button } from './ui/button'
import { Tooltip } from './ui/tooltip'

interface ComposerProps {
  field: RefObject<HTMLTextAreaElement | null>
  label: string
  value: string
  placeholder: string
  onChange: (text: string) => void
  onSubmit: () => void
  canSubmit: boolean
  steering: boolean
  sendLabel: string
  // Spelled out beside the arrow when sending needs no typing.
  sendText?: string
  busy: boolean
  importing: boolean
  onStop: () => void
  onDictate: () => void
  dictateDisabled?: boolean
  attachLabel: string
  onAttach: () => void
  attachDisabled?: boolean
  attachments?: ReactNode
  hidden: boolean
}

const LIMIT = 96

export function Composer(props: ComposerProps) {
  const { field, value, steering, busy, hidden } = props
  useLayoutEffect(() => {
    const el = field.current!
    const fit = () => {
      el.style.height = 'auto'
      el.style.height = Math.min(el.scrollHeight, LIMIT) + 'px'
      el.style.overflowY = el.scrollHeight > LIMIT ? 'auto' : 'hidden'
    }
    fit()
    let width = el.clientWidth
    const observer = new ResizeObserver(() => {
      if (el.clientWidth === width) return
      width = el.clientWidth
      fit()
    })
    observer.observe(el)
    return () => observer.disconnect()
  }, [field, value, hidden])

  return <footer hidden={hidden} data-testid="composer" className="shrink-0 px-3 pb-3">
    <div onMouseDown={event => {
      // The whole box is the text field, including its padding.
      if (event.target === event.currentTarget) {
        event.preventDefault()
        field.current?.focus()
      }
    }} className={'rounded-[13px] border border-edge bg-raised p-[5px] transition-[border-color] duration-120 ' +
      'focus-within:border-accent/65'}>
      {props.attachments}
      <div className="flex items-end gap-0.5">
        {props.importing
          ? <span className="grid size-[30px] shrink-0 place-items-center text-soft" role="status" aria-label="Adding files"><Spinner /></span>
          : <IconButton icon={Paperclip} label={props.attachLabel} tip="top" disabled={props.attachDisabled}
              className="size-[30px] rounded-[8px]" onClick={props.onAttach} />}
        <textarea ref={field} rows={1} aria-label={props.label} placeholder={props.placeholder} value={value}
          onChange={event => props.onChange(event.target.value)}
          onKeyDown={event => {
            if (event.key !== 'Enter' || event.shiftKey || composing(event.nativeEvent)) return
            event.preventDefault()
            props.onSubmit()
          }}
          className={'block min-w-0 flex-1 resize-none bg-transparent px-1 py-[5px] text-lg text-ink outline-none select-text ' +
            'placeholder:whitespace-nowrap'} />
        {busy
          ? <IconButton icon={Square} iconClass="size-3 fill-current" label="Stop" tip="top" className="size-[30px] rounded-[8px] text-ink"
              onClick={props.onStop} />
          : <IconButton icon={Mic} label="Dictate a message" tip="top" className="size-[30px] rounded-[8px]"
              disabled={props.dictateDisabled} onClick={props.onDictate} />}
        <Tooltip label={steering ? 'Steer this answer' : props.sendLabel} keys="↩" side="top">
          <Button variant={steering ? 'tint' : 'primary'} size="bare" aria-label={steering ? 'Steer' : props.sendLabel}
            data-testid="send" disabled={!props.canSubmit} onClick={props.onSubmit}
            className={cn('ml-0.5 h-[30px] min-w-[30px] rounded-[8px]', props.sendText && 'pr-2 pl-3')}>
            {props.sendText}
            <ArrowUp size={16} strokeWidth={2} aria-hidden />
          </Button>
        </Tooltip>
      </div>
    </div>
  </footer>
}

export function RemoveButton({ label, onClick, disabled, className }: {
  label: string
  onClick: () => void
  disabled?: boolean
  className?: string
}) {
  return <button type="button" aria-label={label} disabled={disabled} onClick={onClick}
    className={cn('press grid size-[18px] place-items-center rounded-full disabled:opacity-40', className)}>
    <X size={11} strokeWidth={2.25} aria-hidden />
  </button>
}
