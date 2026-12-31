import katex from 'katex'
import type { LucideIcon } from 'lucide-react'
import { Fragment, memo, useId, type ButtonHTMLAttributes, type ReactNode } from 'react'
import type { Effort } from './state'
import { EFFORTS } from './state'

export const Tex = memo(function Tex({ tex, display = false }: { tex: string; display?: boolean }) {
  const html = katex.renderToString(tex, { displayMode: display, throwOnError: false, trust: false })
  return <span className={display ? 'tex tex-block' : 'tex'} dangerouslySetInnerHTML={{ __html: html }} />
})

export function Rich({ text }: { text: string }) {
  return <>{text.split(/(\$[^$]+\$|\*\*[^*]+\*\*)/).map((part, index) =>
    part.startsWith('$') ? <Tex key={index} tex={part.slice(1, -1)} />
      : part.startsWith('**') ? <strong key={index}>{part.slice(2, -2)}</strong>
        : <Fragment key={index}>{part}</Fragment>)}</>
}

export function Keys({ keys, className = '' }: { keys: string[]; className?: string }) {
  return <span className={'keys ' + className} aria-hidden>{keys.map((key, index) => <kbd key={index}>{key}</kbd>)}</span>
}

export function IconButton({ icon: Icon, label, size = 15, className = '', ...rest }: {
  icon: LucideIcon
  label: string
  size?: number
} & ButtonHTMLAttributes<HTMLButtonElement>) {
  return <button type="button" className={'icon-button ' + className} aria-label={label} title={label} {...rest}>
    <Icon size={size} strokeWidth={1.75} aria-hidden />
  </button>
}

// Native radios keep arrow keys and form semantics.
export function Segmented<T extends string>({ label, value, options, onChange, className = '' }: {
  label: string
  value: T
  options: { value: T; label: ReactNode }[]
  onChange: (value: T) => void
  className?: string
}) {
  const name = useId()
  return <div role="radiogroup" aria-label={label} className={'segmented ' + className}>
    {options.map(option => <label key={option.value} data-active={option.value === value || undefined}>
      <input type="radio" name={name} value={option.value} checked={option.value === value} onChange={() => onChange(option.value)} />
      <span>{option.label}</span>
    </label>)}
  </div>
}

// Five bars for five effort levels.
export function EffortGauge({ effort }: { effort: Effort }) {
  const level = EFFORTS.findIndex(item => item.value === effort)
  return <svg className="gauge" width="15" height="11" viewBox="0 0 15 11" aria-hidden>
    {EFFORTS.map((item, index) => <rect key={item.value} x={index * 3} y={8 - index * 2} width="2" height={3 + index * 2}
      data-on={index <= level || undefined} />)}
  </svg>
}
