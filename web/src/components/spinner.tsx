import { LoaderCircle } from 'lucide-react'
import { cn } from '../lib/cn'

export const Spinner = ({ size = 14, className }: { size?: number; className?: string }) =>
  <LoaderCircle size={size} strokeWidth={1.75} className={cn('spin shrink-0 animate-spin', className)} aria-hidden />
