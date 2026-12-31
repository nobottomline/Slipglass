import 'katex/dist/katex.min.css'
import './focus.css'
import { BookOpen, SlidersHorizontal, SquarePen, X } from 'lucide-react'
import { useCallback, useEffect, useRef, useState, type CSSProperties, type PointerEvent } from 'react'
import type { ConceptMeta, ConceptProps } from '../types'
import {
  answerFor, capturedPage, DICTATED, pastedPage, seedCards, seedFindings, SPOKEN, uid, type Card, type Finding, type Shot,
} from './content'
import { Composer, Island, VOICE_TITLES, type Voice } from './dock'
import { IconButton, Mark, Segments } from './parts'
import { Empty, Stream } from './quick'
import { Research } from './research'
import { chord, DEFAULTS, Settings, type Change } from './settings'

type Pane = 'quick' | 'research'
type Target = 'new' | 'thread'

const NARROW = 660
const MIN_PANE = 310

function Focus({ screen, theme, width, height, onScreenChange, onNote }: ConceptProps) {
  const root = useRef<HTMLDivElement>(null)
  const quickField = useRef<HTMLTextAreaElement>(null)
  const researchField = useRef<HTMLTextAreaElement>(null)

  const [cards, setCards] = useState(seedCards)
  const [focused, setFocused] = useState('seed-crossings')
  const [live, setLive] = useState<string | null>(null)
  const [follow, setFollow] = useState<string | null>(null)
  // An unfinished question on the empty screen is not the one in the thread.
  const [drafts, setDrafts] = useState<Record<Target, string>>({ new: '', thread: '' })
  const [shots, setShots] = useState<Record<Target, Shot[]>>({ new: [], thread: [] })

  const [subject, setSubject] = useState('seed-crossings')
  const [findings, setFindings] = useState(seedFindings)
  const [checking, setChecking] = useState<string | null>(null)
  const [followFinding, setFollowFinding] = useState<string | null>(null)
  const [researchDraft, setResearchDraft] = useState('')
  const [researchShots, setResearchShots] = useState<Shot[]>([])

  const [front, setFront] = useState<Pane>('quick')
  const [voice, setVoice] = useState<Voice>('consent')
  // Where the dictated text goes back to.
  const [origin, setOrigin] = useState<{ screen: 'empty' | 'quick' | 'split'; pane: Pane }>({ screen: 'quick', pane: 'quick' })
  const [share, setShare] = useState(0.45)
  const [preferences, setPreferences] = useState(DEFAULTS)
  const change = useCallback<Change>(next => setPreferences(all => ({ ...all, ...next })), [])
  const { keys } = preferences

  const split = screen === 'split'
  const narrow = width < NARROW
  // Recording started from the empty screen keeps that screen behind it.
  const blank = screen === 'empty' || (screen === 'recording' && origin.screen === 'empty')
  const target: Target = screen === 'empty' ? 'new' : 'thread'
  const setDraft = (text: string) => setDrafts(all => ({ ...all, [target]: text }))

  // Answers arrive block by block.
  const liveCard = cards.find(card => card.id === live)
  const liveAnswer = liveCard?.answers[liveCard.selected]
  const arrived = liveAnswer?.shown ?? 0
  useEffect(() => {
    if (!live || !liveAnswer) return
    if (arrived >= liveAnswer.blocks.length) return setLive(null)
    const timer = setTimeout(() => setCards(all => all.map(card => card.id !== live ? card : {
      ...card, answers: card.answers.map((answer, index) => index === card.selected ? { ...answer, shown: answer.shown + 1 } : answer),
    })), arrived ? 340 : 720)
    return () => clearTimeout(timer)
  }, [live, liveAnswer, arrived])

  const checked = findings.find(item => item.id === checking)
  useEffect(() => {
    if (!checked) return
    if (checked.shown >= checked.topic.report.blocks.length) return setChecking(null)
    const timer = setTimeout(() => setFindings(all => all.map(item =>
      item.id === checked.id ? { ...item, shown: item.shown + 1 } : item)), checked.shown ? 380 : 900)
    return () => clearTimeout(timer)
  }, [checked])

  const ask = (question: string, images: Shot[], more: Partial<Card> = {}, fresh = false) => {
    const topic = answerFor(question, images)
    const card: Card = {
      id: uid(), question: question || (images.length > 1 ? 'Solve these pages' : 'Solve this page'), shots: images, topic,
      answers: [{ blocks: topic.versions[0], shown: 0 }], selected: 0, ...more,
    }
    setCards(all => fresh ? [card] : [...all, card])
    setFocused(card.id)
    setLive(card.id)
    setFollow(card.id)
    setFront('quick')
    if (screen !== 'split') onScreenChange('quick')
  }
  const send = () => {
    ask(drafts[target].trim(), shots[target], {}, screen === 'empty')
    setDraft('')
    setShots(all => ({ ...all, [target]: [] }))
  }
  const capture = () => ask('Solve this and show the steps', [capturedPage()], {}, screen === 'empty')

  const retry = (id: string) => {
    setCards(all => all.map(card => {
      if (card.id !== id) return card
      const blocks = card.topic.versions[card.answers.length % card.topic.versions.length]
      return { ...card, answers: [...card.answers, { blocks, shown: 0 }], selected: card.answers.length }
    }))
    setLive(id)
    setFollow(null)
  }
  const version = (id: string, selected: number) =>
    setCards(all => all.map(card => card.id === id ? { ...card, selected } : card))

  const investigate = (finding: Finding, keep: boolean) => {
    setFindings(all => keep ? [...all, finding] : [finding])
    setChecking(finding.id)
    setFollowFinding(finding.id)
  }
  const verify = (id: string) => {
    const card = cards.find(item => item.id === id)!
    if (subject !== id) {
      setSubject(id)
      investigate({ id: uid(), question: card.question, topic: card.topic, shown: 0 }, false)
    }
    setFront('research')
    onScreenChange('split')
  }
  const dig = () => {
    const question = researchDraft.trim() || 'Check this page'
    investigate({ id: uid(), question, topic: answerFor(question, researchShots), shown: 0 }, true)
    setResearchDraft('')
    setResearchShots([])
  }

  const listen = (next: Voice, pane: Pane = 'quick') => {
    if (screen !== 'recording' && screen !== 'settings') setOrigin({ screen, pane })
    setVoice(next === 'consent' && preferences.instant ? 'call' : next)
    onScreenChange('recording')
  }
  const leaveVoice = useCallback((reason: 'cancelled' | 'limit') => {
    if (reason === 'limit') onNote('The clip reached one minute and was discarded.')
    onScreenChange(origin.screen)
  }, [onNote, onScreenChange, origin.screen])
  const finishVoice = (kind: 'call' | 'dictation', length: string) => {
    // A call question starts a new conversation, as it does in the app.
    if (kind === 'call') return ask(SPOKEN, [], { heard: length }, true)
    const join = (text: string) => text ? `${text.trimEnd()} ${DICTATED}` : DICTATED
    if (origin.pane === 'research') setResearchDraft(join)
    else {
      const key: Target = origin.screen === 'empty' ? 'new' : 'thread'
      setDrafts(all => ({ ...all, [key]: join(all[key]) }))
    }
    onScreenChange(origin.screen)
  }

  const act = (action: 'window' | 'image' | 'audio') => {
    if (action === 'window') capture()
    else if (action === 'audio') listen('consent')
    else {
      setShots(all => ({ ...all, new: [...all.new, pastedPage()].slice(0, 8) }))
      quickField.current?.focus()
    }
  }

  const hide = () => onNote(`${keys.toggle || 'The menu bar icon'} brings the panel back with this conversation.`)

  const onKeyDown = (event: KeyboardEvent) => {
    // Focus drops to the page when the focused button gets disabled. Keys typed elsewhere are not ours.
    const solo = document.querySelectorAll('[data-testid^="concept-frame-"]').length <= 1
    if (!root.current?.contains(event.target as Node) && !(solo && event.target === document.body)) return
    if (screen === 'settings') return
    const pressed = chord(event)
    if (pressed === keys.ask) capture()
    else if (pressed === keys.call) {
      if (screen === 'recording' && voice === 'call') finishVoice('call', '0:01')
      else listen(screen === 'recording' ? 'call' : 'consent')
    } else if (pressed === keys.toggle) hide()
    else return
    event.preventDefault()
  }
  useEffect(() => {
    window.addEventListener('keydown', onKeyDown)
    return () => window.removeEventListener('keydown', onKeyDown)
  })

  const drag = (event: PointerEvent<HTMLDivElement>) => {
    const handle = event.currentTarget
    const box = root.current!.getBoundingClientRect()
    const grab = event.clientX - handle.getBoundingClientRect().left
    const half = handle.getBoundingClientRect().width / 2
    handle.setPointerCapture(event.pointerId)
    const move = (next: globalThis.PointerEvent) => resize((next.clientX - grab + half - box.left) / box.width)
    const stop = () => {
      handle.removeEventListener('pointermove', move)
      handle.removeEventListener('lostpointercapture', stop)
    }
    handle.addEventListener('pointermove', move)
    handle.addEventListener('lostpointercapture', stop)
  }
  const resize = (next: number) => setShare(Math.min(1 - MIN_PANE / width, Math.max(MIN_PANE / width, next)))

  const reset = () => {
    setLive(null)
    onScreenChange('empty')
  }

  if (screen === 'settings') return <div ref={root} className="concept-focus" data-theme={theme} style={{ width, height }}>
    <Settings compact={width < 520} values={preferences} change={change} onClose={() => onScreenChange('quick')} onNote={onNote} />
  </div>

  const switcher = split && narrow && <Segments className="fx-switch" label="Pane" testId="pane-switch" value={front} onChange={setFront}
    options={[{ value: 'quick', label: 'Quick' }, { value: 'research', label: 'Research' }]} />
  const settings = <IconButton icon={SlidersHorizontal} label="Settings" onClick={() => onScreenChange('settings')} />
  const quickShown = !split || !narrow || front === 'quick'
  const researchShown = split && (!narrow || front === 'research')

  return <div ref={root} className="concept-focus" data-theme={theme} tabIndex={-1}
    style={{ width, height, '--share': `${share * 100}%` } as CSSProperties}
    data-split={split ? narrow ? 'stack' : 'side' : undefined} data-front={split ? front : undefined}>
    <section className="fx-pane" data-pane="quick" aria-label="Quick" data-testid="pane-quick" inert={!quickShown}
      onPointerDownCapture={() => split && setFront('quick')} onFocusCapture={() => split && !narrow && setFront('quick')}>
      <div className="fx-plane" />
      {blank ? <Empty keys={keys} listening={screen === 'recording' ? VOICE_TITLES[voice] : null} onAction={act} />
        : <Stream cards={cards} focused={focused} live={live} subject={split ? subject : null} follow={follow}
          onFocus={id => { setFocused(id); setFollow(null) }} onRetry={retry} onVersion={version} onVerify={verify} />}
      <div className="fx-bar">
        <span className="fx-name"><Mark />{!switcher && (blank ? 'LumaKey' : 'Quick')}</span>
        {switcher}
        <div>
          {!blank && <IconButton icon={SquarePen} label="New question" onClick={reset} />}
          {!split && !blank && <IconButton icon={BookOpen} label="Open Research"
            onClick={() => verify(focused)} />}
          {settings}
          {!(split && narrow) && <IconButton icon={X} label="Hide" keys={keys.toggle} onClick={hide} />}
        </div>
      </div>
      <div className="fx-dock">
        {screen === 'recording'
          ? <Island voice={voice} app={preferences.source === 'zoom' ? 'Zoom' : 'Discord'} keys={keys.call}
            onVoice={setVoice} onCancel={leaveVoice} onDone={finishVoice} />
          : <Composer field={quickField} label="Ask Quick" value={drafts[target]} onChange={setDraft} shots={shots[target]}
            onShots={next => setShots(all => ({ ...all, [target]: next }))} onSend={send} onMic={() => listen('dictation')}
            onStop={() => setLive(null)} live={!!live} placeholder={screen === 'empty' ? 'Ask anything' : 'Ask a follow-up'} />}
      </div>
    </section>
    {split && !narrow && <div className="fx-divide" role="separator" aria-orientation="vertical" aria-label="Resize panes" tabIndex={0}
      aria-valuenow={Math.round(share * 100)} aria-valuemin={Math.ceil(MIN_PANE / width * 100)} aria-valuemax={Math.floor(100 - MIN_PANE / width * 100)}
      onPointerDown={drag} onDoubleClick={() => setShare(0.45)}
      onKeyDown={event => {
        if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return
        event.preventDefault()
        resize(share + (event.key === 'ArrowLeft' ? -0.02 : 0.02))
      }} />}
    {split && <section className="fx-pane" data-pane="research" aria-label="Research" data-testid="pane-research" inert={!researchShown}
      onPointerDownCapture={() => setFront('research')} onFocusCapture={() => !narrow && setFront('research')}>
      <div className="fx-plane" />
      <Research findings={findings} live={checking} follow={followFinding} visible={researchShown} />
      <div className="fx-bar">
        <span className="fx-name">{narrow ? <Mark /> : <>Research<span>Math 101</span></>}</span>
        {switcher}
        <div><IconButton icon={X} label="Close Research" onClick={() => onScreenChange('quick')} /></div>
      </div>
      <div className="fx-dock">
        <Composer field={researchField} label="Ask Research" value={researchDraft} onChange={setResearchDraft} shots={researchShots}
          onShots={setResearchShots} onSend={dig} onMic={() => listen('dictation', 'research')} onStop={() => setChecking(null)}
          live={!!checking} placeholder="Ask Research to check" />
      </div>
    </section>}
  </div>
}

export const focusConcept: ConceptMeta = {
  id: 'focus',
  name: 'Focus',
  tagline: 'One answer in front, everything else at rest',
  summary: 'LumaKey as layers of paper on a quiet tray. The answer you are reading is lifted. Older ones settle into a single line with '
    + 'their result, and Research works on the tray beside it until you bring it forward.',
  highlights: [
    'Older answers rest as one line with the result and lift again on a click',
    'Quick and Research trade places in depth, so there is no divider between two columns',
    'A citation opens into the source page and folds back into the same mark',
    'The composer becomes the recorder in the same spot at the bottom of the window',
    'Settings draw what gets captured and what the call can see',
  ],
  Component: Focus,
}
