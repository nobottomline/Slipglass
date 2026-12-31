import { useEffect, useState } from 'react'
import { Segments } from './controls'

export type Audio = 'consent' | 'call' | 'mic'

const LIMIT = 60
const BARS = 96
const START = { consent: 0, call: 21, mic: 4 }
const clock = (seconds: number) => `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, '0')}`

/** A steady stand-in for speech loudness: phrases, pauses and syllables. 0 to 1. */
function level(t: number) {
  const phrase = Math.max(0, Math.sin(t * 0.62) + 0.55)
  const syllable = Math.abs(Math.sin(t * 4.7) * 0.6 + Math.sin(t * 7.9 + 1.3) * 0.4)
  return Math.min(1, 0.08 + phrase * syllable * 1.05)
}

export function Ribbon({ audio, showStates, sample, onAudio, onRecord, onCancel, onFinish, onExpire }: {
  audio: Audio
  showStates: boolean
  /** Opens partway through a clip, so the trace has something to show. */
  sample: boolean
  onAudio: (audio: Audio) => void
  onRecord: () => void
  onCancel: () => void
  onFinish: (audio: Audio, length: string) => void
  onExpire: () => void
}) {
  const [elapsed, setElapsed] = useState(sample ? START[audio] : 0)
  const [remember, setRemember] = useState(false)
  const live = audio !== 'consent'

  useEffect(() => {
    if (!live) return
    const from = performance.now() - elapsed * 1000
    const timer = setInterval(() => setElapsed(Math.min(LIMIT, (performance.now() - from) / 1000)), 100)
    return () => clearInterval(timer)
    // The clock starts once per recording. `elapsed` is only its starting point.
    // The parent remounts the ribbon for every new recording.
  }, [live])

  const length = clock(elapsed)
  const finish = () => onFinish(audio, length)
  useEffect(() => { if (live && elapsed >= LIMIT) onExpire() }, [live, elapsed, onExpire])
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      const toggle = event.altKey && event.code === 'KeyS'
      if (event.key === 'Escape') onCancel()
      else if (toggle && audio === 'call') finish()
      else if (toggle && audio === 'consent') onRecord()
      else return
      event.preventDefault()
      event.stopPropagation()
    }
    window.addEventListener('keydown', onKey, true)
    return () => window.removeEventListener('keydown', onKey, true)
  })

  return <section className="cv-ribbon" data-audio={audio} aria-label={audio === 'mic' ? 'Dictation' : 'Call recording'}>
    {showStates && <Segments label="Recording state" className="cv-ribbon-states" value={audio} onChange={onAudio} options={[
      { value: 'consent', label: 'Consent' }, { value: 'call', label: 'Discord call' }, { value: 'mic', label: 'Microphone' },
    ]} />}
    <div className="cv-ribbon-stage">
      {live
        ? <Trace elapsed={elapsed} />
        : <div className="cv-consent">
          <h2>Record the Discord call?</h2>
          <p>Your microphone stays off. Codex transcribes the clip before it answers. Ask everyone on the call first.</p>
        </div>}
    </div>
    <div className="cv-ribbon-foot">
      {live
        ? <p className="cv-ribbon-label"><i className="cv-live-dot" aria-hidden />
          <span>{audio === 'call' ? 'Recording Discord' : 'Dictating'}</span>
          <time role="timer">{length}</time></p>
        : <label className="cv-check"><input type="checkbox" checked={remember} onChange={event => setRemember(event.target.checked)} />Don’t ask again</label>}
      <button type="button" className="cv-button" onClick={onCancel}>{live ? 'Discard' : 'Cancel'}</button>
      <button type="button" className="cv-button cv-primary" onClick={() => live ? finish() : onRecord()}>
        {audio === 'consent' ? 'Record' : audio === 'call' ? 'Send' : 'Transcribe'}
        {audio !== 'mic' && <kbd>⌥S</kbd>}
      </button>
    </div>
  </section>
}

/** One minute from edge to edge, so the trace also shows how much time is left. */
function Trace({ elapsed }: { elapsed: number }) {
  const step = LIMIT / BARS
  const head = Math.min(BARS - 1, Math.floor(elapsed / step))
  return <div className="cv-trace" aria-hidden>
    <div className="cv-bars">
      {Array.from({ length: BARS }, (_, i) => {
        const loud = i > head ? 0 : level(i === head ? elapsed : i * step + 0.21)
        return <i key={i} data-state={i === head ? 'head' : i < head ? 'past' : undefined} style={{ height: `${2 + loud * 40}px` }} />
      })}
    </div>
    <div className="cv-ticks"><span>0:00</span><span>0:15</span><span>0:30</span><span>0:45</span><span>1:00</span></div>
  </div>
}
