import { FileText, Pencil } from 'lucide-react'
import { memo } from 'react'
import { cn } from '../lib/cn'
import { CopyButton } from './copy-button'
import { IconButton } from './icon-button'

function Gallery({ previews }: { previews: string[] }) {
  const single = previews.length === 1
  return <div className="previews flex max-w-[272px] flex-wrap justify-end gap-1.5">
    {previews.map((data, i) => <img key={i} alt={`Screenshot ${i + 1}`} draggable={false} src={'data:image/jpeg;base64,' + data}
      className={cn('rounded-[8px] border border-line bg-fill object-cover object-top',
        single ? 'h-[116px] w-[176px]' : 'h-[58px] w-[86px]')} />)}
  </div>
}

interface PromptProps {
  text: string
  previews?: string[]
  files?: string[]
  // Left out while the turn is still being answered. The space stays reserved.
  onCopy?: () => Promise<boolean>
  onEdit?: () => void
  locked: boolean
}

export const Prompt = memo(function Prompt({ text, previews = [], files = [], onCopy, onEdit, locked }: PromptProps) {
  if (!text && !previews.length && !files.length) return null
  return <div className="prompt group flex items-end justify-end gap-1" data-testid="prompt">
    <div className={cn('prompt-actions flex shrink-0 pb-0.5', !onCopy && 'invisible')}>
      <CopyButton dense className="copyPrompt" label="Copy message" onCopy={onCopy ?? (async () => false)} />
      <IconButton dense className="edit" icon={Pencil} label="Edit message" disabled={locked} onClick={onEdit} />
    </div>
    <div className="flex min-w-0 flex-col items-end gap-1.5">
      {!!previews.length && <Gallery previews={previews} />}
      {!!files.length && <div className="flex max-w-full flex-wrap justify-end gap-1">
        {files.map((name, i) => <span key={i}
          className="inline-flex h-6 max-w-[200px] items-center gap-1.5 rounded-[6px] border border-line px-2 text-sm text-soft">
          <FileText size={13} strokeWidth={1.75} className="shrink-0 text-faint" aria-hidden />
          <span className="truncate">{name}</span>
        </span>)}
      </div>}
      {text && <div className={'question w-fit max-w-full rounded-[12px] rounded-br-[4px] bg-fill px-3 py-1.5 text-lg whitespace-pre-wrap ' +
        'cursor-auto select-text'}>{text}</div>}
    </div>
  </div>
})
