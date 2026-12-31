import 'katex/dist/katex.min.css'
import katex from 'katex'
import { Fragment, useMemo, type ReactNode } from 'react'

export function Tex({ tex, display = false }: { tex: string; display?: boolean }) {
  const html = useMemo(() => katex.renderToString(tex, { displayMode: display, throwOnError: false, strict: 'ignore' }), [tex, display])
  return <span className={display ? 'cv-tex-display' : 'cv-tex'} dangerouslySetInnerHTML={{ __html: html }} />
}

/** Prose with `\(inline math\)` and, when a handler is given, `[1]` citations. */
export function Rich({ body, cite }: { body: string; cite?: (label: string) => ReactNode }) {
  return body.split(/(\\\(.*?\\\)|\[\d+\][.,]?)/g).map((part, i) => {
    if (part.startsWith('\\(')) return <Tex key={i} tex={part.slice(2, -2)} />
    const label = cite && /^\[(\d+)\](.?)$/.exec(part)
    // The punctuation stays on the citation's line.
    if (label) return <span key={i} className="cv-hold">{cite(label[1])}{label[2]}</span>
    return <Fragment key={i}>{part}</Fragment>
  })
}
