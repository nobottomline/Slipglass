import { CircleAlert } from 'lucide-react'
import type { ReactNode } from 'react'

export function ErrorNotice({ children, action }: { children: ReactNode; action?: ReactNode }) {
  return <div role="alert" data-testid="error"
    className="mx-3 mb-2 flex items-start gap-2 rounded-[9px] bg-warn-fill py-2 pr-2 pl-2.5 text-warn">
    <CircleAlert size={15} strokeWidth={1.75} className="mt-px shrink-0" aria-hidden />
    <div className="max-h-[54px] min-w-0 flex-1 overflow-y-auto select-text">{children}</div>
    {action}
  </div>
}
