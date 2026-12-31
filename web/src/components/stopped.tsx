import { Pencil } from 'lucide-react'
import { CopyButton } from './copy-button'
import { IconButton } from './icon-button'

export function StoppedPrompt({ text, onCopy, onEdit, locked }: {
  text: string
  onCopy: () => Promise<boolean>
  onEdit: () => void
  locked: boolean
}) {
  return <div data-testid="stopped" className="flex items-start gap-1 rounded-[14px] bg-float py-2 pr-2 pl-3.5 shadow-lift">
    <div className="min-w-0 flex-1 py-0.5">
      <div className="text-sm text-faint">Stopped before an answer</div>
      <p className="line-clamp-2 whitespace-pre-wrap select-text">{text}</p>
    </div>
    <CopyButton label="Copy stopped message" onCopy={onCopy} />
    <IconButton icon={Pencil} label="Edit stopped message" disabled={locked} onClick={onEdit} />
  </div>
}
