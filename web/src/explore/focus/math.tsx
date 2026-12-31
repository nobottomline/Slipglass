import katex from 'katex'
import { Fragment, useLayoutEffect, useMemo, useRef } from 'react'
import { renderPlot } from '../../lib/plot'
import type { Block } from './content'

export function Tex({ children, display = false }: { children: string; display?: boolean }) {
  const html = useMemo(() => katex.renderToString(children, { displayMode: display, throwOnError: false }), [children, display])
  return <span className={display ? 'fx-display' : undefined} dangerouslySetInnerHTML={{ __html: html }} />
}

export type OpenSource = (from: HTMLElement) => void

export function Inline({ text, onCite }: { text: string; onCite?: OpenSource }) {
  return text.split(/(\$[^$]+\$(?:\s\[\d+\])?[.,:]?|\*\*[^*]+\*\*|\[\d+\])/).map((part, index) => {
    if (part.startsWith('$')) {
      const end = part.lastIndexOf('$')
      // Punctuation and citations stay on the line of the formula they follow.
      return <span key={index} className={end < part.length - 1 ? 'fx-hold' : undefined}><Tex>{part.slice(1, end)}</Tex>
        {end < part.length - 1 && <Inline text={part.slice(end + 1)} onCite={onCite} />}</span>
    }
    if (part.startsWith('**')) return <strong key={index}>{part.slice(2, -2)}</strong>
    if (/^\[\d+\]$/.test(part)) return <button key={index} type="button" className="fx-cite" data-testid="cite"
      aria-label={`Open source ${part.slice(1, -1)}`} onClick={event => onCite?.(event.currentTarget)}>{part.slice(1, -1)}</button>
    return <Fragment key={index}>{part}</Fragment>
  })
}

// Keeps its zoom and pan for as long as the source stays the same.
function Plot({ source }: { source: string }) {
  const host = useRef<HTMLDivElement>(null)
  useLayoutEffect(() => { host.current!.replaceChildren(renderPlot(source)) }, [source])
  return <div ref={host} className="fx-plot" />
}

export function Blocks({ blocks, onCite }: { blocks: Block[]; onCite?: OpenSource }) {
  return blocks.map((block, index) => <div key={index} className="fx-block" data-mark={'mark' in block && block.mark || undefined}>
    {'p' in block ? <p><Inline text={block.p} onCite={onCite} /></p>
      : 'tex' in block ? <Tex display>{block.tex}</Tex>
      : <Plot source={block.plot} />}
  </div>)
}
