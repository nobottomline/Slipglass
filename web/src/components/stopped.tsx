import { ArrowUp, Pencil, X } from 'lucide-react'
import { useEffect, useState } from 'react'
import { CopyButton } from './copy-button'
import { IconButton } from './icon-button'

export function StoppedPrompt({ text, onCopy, onEdit, locked, separateEdit = false, onSubmitSeparate }: {
  text: string
  onCopy: () => Promise<boolean>
  onEdit: () => void
  locked: boolean
  separateEdit?: boolean
  onSubmitSeparate?: (edited: string) => void
}) {
  const [editing, setEditing] = useState(false)
  const [value, setValue] = useState(text)

  useEffect(() => {
    setValue(text)
    setEditing(false)
  }, [text])

  if (editing && separateEdit && onSubmitSeparate) {
    const canSend = !locked && value.trim().length > 0
    return <div data-testid="stopped" className="rounded-[14px] bg-float p-2.5 shadow-lift">
      <div className="mb-1.5 flex items-center gap-1 pl-1">
        <div className="min-w-0 flex-1 text-sm text-faint">Edit stopped message</div>
        <CopyButton label="Copy stopped message" onCopy={onCopy} />
        <IconButton icon={X} label="Cancel editing stopped message" onClick={() => { setValue(text); setEditing(false) }} />
      </div>
      <div className="flex items-end gap-1.5">
        <textarea
          aria-label="Stopped message"
          rows={2}
          value={value}
          onChange={event => setValue(event.target.value)}
          onKeyDown={event => {
            if (event.key === 'Enter' && !event.shiftKey && !event.nativeEvent.isComposing && canSend) {
              event.preventDefault()
              onSubmitSeparate(value)
              setEditing(false)
            } else if (event.key === 'Escape') {
              event.preventDefault()
              setValue(text)
              setEditing(false)
            }
          }}
          className="min-h-[44px] flex-1 resize-none rounded-[10px] bg-well px-2.5 py-1.5 text-sm text-ink outline-none focus:ring-1 focus:ring-accent"
        />
        <IconButton icon={ArrowUp} label="Send stopped message" disabled={!canSend}
          onClick={() => { onSubmitSeparate(value); setEditing(false) }} />
      </div>
    </div>
  }

  return <div data-testid="stopped" className="flex items-start gap-1 rounded-[14px] bg-float py-2 pr-2 pl-3.5 shadow-lift">
    <div className="min-w-0 flex-1 py-0.5">
      <div className="text-sm text-faint">Stopped before an answer</div>
      <p className="line-clamp-2 whitespace-pre-wrap select-text">{text}</p>
    </div>
    <CopyButton label="Copy stopped message" onCopy={onCopy} />
    <IconButton icon={Pencil} label="Edit stopped message" disabled={locked}
      onClick={() => separateEdit && onSubmitSeparate ? setEditing(true) : onEdit()} />
  </div>
}
