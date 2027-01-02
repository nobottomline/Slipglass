import { ArrowUp, Image, Mic, Paperclip, Square, X } from 'lucide-react'
import { useLayoutEffect, type ReactNode, type RefObject } from 'react'
import type { DraftThumbnail } from '../bridge/types'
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
  dictateConnecting?: boolean
  onCancelDictate?: () => void
  attachLabel: string
  onAttach: () => void
  attachDisabled?: boolean
  attachments?: ReactNode
  hidden: boolean
}

const LIMIT = 116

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

  return <footer hidden={hidden} data-testid="composer">
    <div onMouseDown={event => {
      // The whole box is the text field, including its padding.
      if (event.target === event.currentTarget) {
        event.preventDefault()
        field.current?.focus()
      }
    }} className="p-1.5">
      {props.attachments}
      <div className="flex items-end">
        {props.importing
          ? <span className="grid size-8 shrink-0 place-items-center text-soft" role="status" aria-label="Adding files"><Spinner /></span>
          : <IconButton icon={Paperclip} label={props.attachLabel} tip="top" disabled={props.attachDisabled || props.dictateConnecting}
              className="size-8 rounded-full" onClick={props.onAttach} />}
        <textarea ref={field} rows={1} aria-label={props.label} placeholder={props.placeholder} value={value}
          readOnly={props.dictateConnecting}
          onChange={event => props.onChange(event.target.value)}
          onKeyDown={event => {
            if (event.key !== 'Enter' || event.shiftKey || composing(event.nativeEvent)) return
            event.preventDefault()
            if (!event.repeat && !props.dictateConnecting) props.onSubmit()
          }}
          className={'block min-w-0 flex-1 resize-none bg-transparent px-1.5 py-1.5 text-lg text-ink outline-none select-text ' +
            'placeholder:whitespace-nowrap'} />
        {props.dictateConnecting
          ? <Tooltip label="Connecting microphone…" keys="Esc" side="top">
              <Button variant="ghost" size="bare" aria-label="Cancel connecting microphone" data-testid="dictation-connecting"
                onClick={props.onCancelDictate} className="size-8 rounded-full text-soft">
                <Spinner />
              </Button>
            </Tooltip>
          : <IconButton icon={Mic} label="Dictate a message" tip="top" className="size-8 rounded-full"
              disabled={props.dictateDisabled || busy} onClick={props.onDictate} />}
        {busy && !props.canSubmit && !props.dictateConnecting
          ? <Tooltip key="stop" label="Stop" side="top">
              <Button variant="ink" size="bare" aria-label="Stop" data-testid="stop" onClick={props.onStop}
                className="ml-0.5 h-8 min-w-8 rounded-full">
                <Square size={12} strokeWidth={0} className="fill-current" aria-hidden />
              </Button>
            </Tooltip>
          : <Tooltip key="send" label={steering ? 'Steer this answer' : props.sendLabel} keys="↩" side="top">
              <Button variant="primary" size="bare" aria-label={steering ? 'Steer' : props.sendLabel}
                data-testid="send" disabled={!props.canSubmit || props.dictateConnecting} onClick={props.onSubmit}
                className={cn('ml-0.5 h-8 min-w-8 rounded-full', props.sendText && 'pr-2.5 pl-3.5')}>
                {props.sendText}
                <ArrowUp size={17} strokeWidth={2.25} aria-hidden />
              </Button>
            </Tooltip>}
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

export function DraftImages({ images, names, disabled, onRemove }: {
  images: DraftThumbnail[]
  names?: string[]
  disabled: boolean
  onRemove: (id: string) => void
}) {
  if (!images.length) return null
  return <div data-testid={names ? 'attachments' : 'draft-images'}
    className={cn(names && 'attachments', 'flex gap-2.5 overflow-x-auto px-1.5 pt-2 pb-1.5 [scrollbar-width:none]')}>
    {images.map(({ id, preview }, index) => {
      const name = names?.[index]
      const label = name ?? `Page ${index + 1}`
      return <div key={id} data-attachment-id={id} className="relative shrink-0">
        {preview
          ? <img src={'data:image/jpeg;base64,' + preview} alt={label} draggable={false}
              className="h-12 w-[72px] rounded-[8px] bg-fill object-cover object-top shadow-[0_0_0_0.5px_var(--color-edge)]" />
          : <span className="flex h-12 w-[72px] flex-col items-center justify-center rounded-[8px] bg-fill px-1.5 text-soft">
              <Image size={16} aria-hidden />
              <span className="max-w-full truncate text-xs">{label}</span>
            </span>}
        <RemoveButton label={`Remove ${name ?? 'page ' + (index + 1)}`} disabled={disabled}
          className="absolute -top-1.5 -right-1.5 bg-ink text-sheet active:bg-soft"
          onClick={() => onRemove(id)} />
      </div>
    })}
  </div>
}
