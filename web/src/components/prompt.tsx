import { FileText, Pencil } from 'lucide-react'
import { memo, useState } from 'react'
import { cn } from '../lib/cn'
import { CopyButton } from './copy-button'
import { IconButton } from './icon-button'

const jpeg = (data: string) => 'data:image/jpeg;base64,' + data

function Gallery({ previews }: { previews: string[] }) {
  const [large, setLarge] = useState(false)
  return <button type="button" aria-expanded={large} onClick={() => setLarge(!large)}
    aria-label={(large ? 'Shrink ' : 'Enlarge ') + (previews.length > 1 ? 'screenshots' : 'screenshot')}
    className="previews press flex max-w-full flex-wrap gap-1.5 rounded-[8px] active:opacity-75">
    {previews.map((data, i) => <img key={i} alt={`Screenshot ${i + 1}`} draggable={false} src={jpeg(data)}
      className={cn('rounded-[8px] bg-fill shadow-[0_0_0_0.5px_var(--color-edge),0_1px_3px_#0a101a24]',
        large ? 'h-auto w-[300px] max-w-full' : 'h-9 w-[54px] object-cover object-top')} />)}
  </button>
}

interface PromptProps {
  text: string
  previews?: string[]
  files?: string[]
  // Stands in for the question when it is only an image.
  label?: string
  // Left out while the turn is still being answered. The space stays reserved.
  onCopy?: () => Promise<boolean>
  onEdit?: () => void
  locked: boolean
  size?: 'card' | 'report'
}

export const Prompt = memo(function Prompt({ text, previews = [], files = [], label, onCopy, onEdit, locked }: PromptProps) {
  if (!text && !previews.length && !files.length) return null
  const actions = <div className={cn('prompt-actions flex shrink-0 items-center', !onCopy && 'invisible')}>
    <CopyButton dense className="copyPrompt" label="Copy message" onCopy={onCopy ?? (async () => false)} />
    <IconButton dense className="edit" icon={Pencil} label="Edit message" disabled={locked} onClick={onEdit} />
  </div>
  return <div className="prompt flex flex-col items-end gap-1.5" data-testid="prompt">
    {!!previews.length && <div className="flex max-w-full items-center justify-end gap-1.5">
      {!text && !files.length && actions}
      <div className="flex max-w-full items-center gap-2">
        {!text && label && <span className="shrink-0 text-sm text-soft">{label}</span>}
        <Gallery previews={previews} />
      </div>
    </div>}
    {!!files.length && <div className="flex max-w-full items-center justify-end gap-1.5">
      {!text && actions}
      <div className="flex max-w-full flex-wrap justify-end gap-1">
        {files.map((name, i) => <span key={i}
          className="inline-flex h-6 max-w-[220px] items-center gap-1.5 rounded-[8px] bg-hover px-2 text-sm text-soft">
          <FileText size={13} strokeWidth={1.75} className="shrink-0 text-faint" aria-hidden />
          <span className="truncate">{name}</span>
        </span>)}
      </div>
    </div>}
    {text && <div className="flex w-full items-center justify-end gap-1.5">
      {actions}
      <div className="question bubble max-w-[85%] rounded-[14px] px-3.5 py-2 text-lg leading-[20px] text-ink whitespace-pre-wrap cursor-auto select-text">
        {text}
      </div>
    </div>}
  </div>
})
