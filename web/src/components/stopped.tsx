import { Pencil } from 'lucide-react'
import { CopyButton } from './copy-button'
import { IconButton } from './icon-button'

export function StoppedPrompt({ text, onCopy, onEdit, locked }: {
  text: string
  onCopy: () => Promise<boolean>
  onEdit: () => void
  locked: boolean
}) {
  return <div data-testid="stopped" className="mx-3 mb-2 flex items-start gap-1 rounded-[9px] border border-line py-1.5 pr-1.5 pl-3">
    <div className="min-w-0 flex-1 py-0.5">
      <div className="text-sm text-faint">Stopped before an answer</div>
      <p className="line-clamp-2 whitespace-pre-wrap select-text">{text}</p>
    </div>
    <CopyButton label="Copy stopped message" onCopy={onCopy} />
    <IconButton icon={Pencil} label="Edit stopped message" disabled={locked} onClick={onEdit} />
  </div>
}
