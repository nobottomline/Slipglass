import { FileText, Image, Pencil } from 'lucide-react'
import { memo, useState } from 'react'
import { cn } from '../lib/cn'
import { CopyButton } from './copy-button'
import { IconButton } from './icon-button'

const jpeg = (data: string) => 'data:image/jpeg;base64,' + data

function Gallery({ previews }: { previews: string[] }) {
  const [large, setLarge] = useState(false)
  const available = previews.some(Boolean)
  return <button type="button" disabled={!available} aria-expanded={large} onClick={() => setLarge(!large)}
    aria-label={!available ? 'Preview unavailable' : (large ? 'Shrink ' : 'Enlarge ') + (previews.length > 1 ? 'screenshots' : 'screenshot')}
    className="previews press flex max-w-full flex-wrap gap-1.5 rounded-[8px] active:opacity-75">
    {previews.map((data, i) => !data
      ? <span key={i} role="img" aria-label={`Screenshot ${i + 1} preview unavailable`}
          className="grid h-9 w-[54px] place-items-center rounded-[8px] bg-fill text-soft">
          <Image size={16} aria-hidden />
        </span>
      : <img key={i} alt={`Screenshot ${i + 1}`} draggable={false} src={jpeg(data)}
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
  return <div className="prompt flex flex-col items-end" data-testid="prompt">
    {!!previews.length && <div className="mb-1.5 flex max-w-full items-center justify-end gap-2">
      {!text && label && <span className="shrink-0 text-sm text-soft">{label}</span>}
      <Gallery previews={previews} />
    </div>}
    {!!files.length && <div className="mb-1.5 flex max-w-full flex-wrap justify-end gap-1">
      {files.map((name, i) => <span key={i}
        className="inline-flex h-6 max-w-[220px] items-center gap-1.5 rounded-[8px] bg-hover px-2 text-sm text-soft">
        <FileText size={13} strokeWidth={1.75} className="shrink-0 text-faint" aria-hidden />
        <span className="truncate">{name}</span>
      </span>)}
    </div>}
    {text && <div className="question bubble max-w-[85%] rounded-[14px] px-3.5 py-2 text-lg leading-[20px] text-ink whitespace-pre-wrap cursor-auto select-text">
      {text}
    </div>}
    <div className={cn('prompt-actions mt-1 -mr-1 flex shrink-0 items-center justify-end', !onCopy && 'invisible')}>
      <CopyButton dense className="copyPrompt" label="Copy message" onCopy={onCopy ?? (async () => false)} />
      <IconButton dense className="edit" icon={Pencil} label="Edit message" disabled={locked} onClick={onEdit} />
    </div>
  </div>
})
