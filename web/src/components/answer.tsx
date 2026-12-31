import { memo, useLayoutEffect, useRef } from 'react'
import type { LectureSource } from '../bridge/types'
import { bindCitations, sourceKey } from '../lib/citations'
import { renderAnswer } from '../lib/markdown'
import { createStore, useStore, type Store } from '../lib/store'

const idle = createStore('')

interface AnswerProps {
  text: string
  // The turn being written reads its text here, so a chunk re-renders one element.
  live?: Store<string>
  citations?: { sources: LectureSource[]; courseOnly: boolean }
  onSource?: (index: number, from: HTMLElement) => void
}

// Only these read differently once the answer is final.
const hasUnverified = (text: string, sources: LectureSource[]) =>
  [...text.matchAll(/\[(D\d+:\d+)\]/g)].some(([, key]) => !sources.some(source => sourceKey(source) === key))

export const Answer = memo(function Answer({ text, live, citations, onSource }: AnswerProps) {
  const ref = useRef<HTMLElement>(null)
  const streamed = useStore(live ?? idle)
  const source = live ? streamed : text
  const running = !!live
  useLayoutEffect(() => {
    renderAnswer(source, !running, ref.current!, citations && {
      decorate: tree => bindCitations(tree, { ...citations, running }),
      salt: [citations.courseOnly, running && hasUnverified(source, citations.sources),
        ...citations.sources.map(sourceKey)].join(),
    })
  }, [source, running, citations])
  return <article ref={ref} className="answer" data-testid="answer" aria-busy={running} onClick={event => {
    const cite = (event.target as HTMLElement).closest<HTMLElement>('.cite')
    if (cite) onSource?.(Number(cite.dataset.source), cite)
  }} />
})
