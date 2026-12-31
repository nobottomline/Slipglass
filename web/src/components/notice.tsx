import { CircleAlert } from 'lucide-react'
import type { ReactNode } from 'react'

export function ErrorNotice({ children, action }: { children: ReactNode; action?: ReactNode }) {
  return <div role="alert" data-testid="error" className="overflow-hidden rounded-[14px] bg-float text-warn shadow-lift">
    <div className="flex items-start gap-2 bg-warn-fill py-2.5 pr-2.5 pl-3.5">
      <CircleAlert size={15} strokeWidth={1.75} className="mt-px shrink-0" aria-hidden />
      <div className="max-h-[54px] min-w-0 flex-1 overflow-y-auto select-text">{children}</div>
      {action}
    </div>
  </div>
}
