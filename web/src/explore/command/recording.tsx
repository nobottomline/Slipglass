import { AudioLines, Mic } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { Segmented } from './parts'
import { useApp } from './state'

export type DeckMode = 'consent' | 'call' | 'dictation'
const LIMIT = 60
const GAP = 5
const SCALE = [{ db: 0, level: 1 }, { db: -12, level: 0.72 }, { db: -24, level: 0.44 }, { db: -48, level: 0.12 }]

export const clock = (seconds: number) =>
  `${String(Math.floor(seconds / 60)).padStart(2, '0')}:${String(Math.floor(seconds % 60)).padStart(2, '0')}`

// A speech-like envelope: phrases, syllables, and short pauses.
function level(tick: number) {
  const phrase = Math.max(0.05, 0.42 + 0.5 * Math.sin(tick / 11) + 0.4 * Math.sin(tick / 4.7 + 1))
  const syllable = 0.55 + 0.45 * Math.abs(Math.sin(tick * 1.7) * Math.cos(tick * 0.61))
  return Math.min(0.96, 0.04 + 0.78 * phrase * syllable)
}

function Meter({ live, bars }: { live: boolean; bars: number }) {
  const path = useRef<SVGPathElement>(null)
  const head = useRef<SVGPathElement>(null)
  useEffect(() => {
    let tick = 366
    const draw = () => {
      let d = ''
      for (let i = 0; i < bars; i++) {
        d += `M${i + 0.5} 100V${100 - (live ? level(tick - bars + i) * 100 : 1.2)}`
      }
      path.current!.setAttribute('d', d)
      head.current!.setAttribute('d', `M${bars + 0.5} 100V${100 - (live ? level(tick) * 100 : 1.2)}`)
    }
    draw()
    if (!live) return
    const slow = matchMedia('(prefers-reduced-motion: reduce)').matches
    const timer = setInterval(() => { tick += 1; draw() }, slow ? 600 : 80)
    return () => clearInterval(timer)
  }, [live, bars])
  return <svg className="meter" viewBox={`0 0 ${bars + 1} 100`} preserveAspectRatio="none" aria-hidden>
    <path ref={path} className="meter-history" /><path ref={head} className="meter-head" />
  </svg>
}

export function Deck({ width, mode, onMode, start, onElapsed, onCancel, onSend }: {
  width: number
  mode: DeckMode
  onMode: (mode: DeckMode) => void
  start: number
  onElapsed: (seconds: number) => void
  onCancel: () => void
  onSend: () => void
}) {
  const { config } = useApp()
  const [seconds, setSeconds] = useState(start)
  const live = mode !== 'consent' && seconds < LIMIT
  useEffect(() => {
    if (!live) return
    const timer = setInterval(() => setSeconds(value => Math.min(LIMIT, value + 0.1)), 100)
    return () => clearInterval(timer)
  }, [live])
  const whole = Math.floor(seconds)
  useEffect(() => onElapsed(whole), [onElapsed, whole])
  const change = (next: DeckMode) => { setSeconds(0); onMode(next) }
  const model = config.provider === 'codex' ? 'Codex' : 'your API'
  const copy = {
    consent: { title: `Record audio from ${config.callApp}?`, body: 'Make sure everyone on the call agrees. Nothing is sent until you press Send.', action: 'Start recording' },
    call: { title: seconds >= LIMIT ? 'One-minute limit reached' : `Recording ${config.callApp}`, body: 'Your microphone and browser tabs are left out.', action: 'Send' },
    dictation: { title: seconds >= LIMIT ? 'One-minute limit reached' : 'Recording your microphone', body: `The clip goes to ${model} for transcription. The text lands in your draft.`, action: 'Transcribe' },
  }[mode]
  return <div className="deck" data-mode={mode}>
    <span className="deck-elapsed" style={{ transform: `scaleX(${mode === 'consent' ? 0 : seconds / LIMIT})` }} aria-hidden />
    <Segmented label="Recording mode" className="deck-modes" value={mode} onChange={change} options={[
      { value: 'consent', label: 'Consent' }, { value: 'call', label: 'Live Call' }, { value: 'dictation', label: 'Dictation' },
    ]} />
    <div className="deck-head">
      <span className="deck-timer" role="timer" aria-label={`${whole} seconds of ${LIMIT}`}>{clock(seconds)}<small>/ {clock(LIMIT)}</small></span>
      <span className="deck-source">{mode === 'dictation'
        ? <><Mic size={13} strokeWidth={1.9} aria-hidden />Microphone</>
        : <><AudioLines size={13} strokeWidth={1.9} aria-hidden />{config.callApp} · Filtered</>}</span>
    </div>
    <div className="deck-meter">
      {SCALE.map(({ db, level }) => <span key={db} className="deck-scale" style={{ top: `${100 - level * 100}%` }}><i>{String(db).replace('-', '−')}</i></span>)}
      <Meter live={live} bars={Math.max(24, Math.floor((width - 72) / GAP))} />
    </div>
    <div className="deck-copy">
      <h2>{copy.title}</h2>
      <p>{copy.body}</p>
    </div>
    <div className="deck-controls">
      <button type="button" className="deck-button" onClick={onCancel}><kbd>Esc</kbd>Cancel</button>
      <button type="button" className="deck-button deck-send" onClick={mode === 'consent' ? () => change('call') : onSend}><kbd>↩</kbd>{copy.action}</button>
    </div>
  </div>
}
