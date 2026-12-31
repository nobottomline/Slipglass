import { ArrowUp, Mic, Plus, Square, X } from 'lucide-react'
import { useEffect, useLayoutEffect, useRef, useState, type ReactNode, type RefObject } from 'react'
import { uid, type Shot } from './content'
import { IconButton, Keys, Segments, ShotView } from './parts'

// The capsule floats over the thread. Its height is published as --dock so the
// thread can scroll clear of it, and it eases when the content inside changes.
export function Capsule({ children, mode }: { children: ReactNode; mode: string }) {
  const shell = useRef<HTMLDivElement>(null)
  const inner = useRef<HTMLDivElement>(null)
  useLayoutEffect(() => {
    const measure = () => {
      const height = inner.current!.offsetHeight
      shell.current!.style.height = `${height}px`
      shell.current!.closest<HTMLElement>('.fx-pane')!.style.setProperty('--dock', `${height}px`)
    }
    measure()
    const observer = new ResizeObserver(measure)
    observer.observe(inner.current!)
    return () => observer.disconnect()
  }, [])
  return <div ref={shell} className="fx-capsule" data-mode={mode} data-testid="capsule">
    <div ref={inner} key={mode} className="fx-capsule-body">{children}</div>
  </div>
}

export function Composer({ value, onChange, shots, onShots, onSend, onMic, onStop, live, placeholder, field, label }: {
  value: string
  onChange: (text: string) => void
  shots: Shot[]
  onShots: (shots: Shot[]) => void
  onSend: () => void
  onMic: () => void
  onStop: () => void
  live: boolean
  placeholder: string
  field: RefObject<HTMLTextAreaElement | null>
  label: string
}) {
  const picker = useRef<HTMLInputElement>(null)
  useLayoutEffect(() => {
    const el = field.current!
    const fit = () => {
      el.style.height = '0'
      el.style.height = `${Math.min(el.scrollHeight, 116)}px`
    }
    fit()
    let width = el.clientWidth
    const observer = new ResizeObserver(() => {
      if (el.clientWidth === width) return
      width = el.clientWidth
      fit()
    })
    observer.observe(el)
    return () => observer.disconnect()
  }, [value, field])

  const add = (files: Iterable<File>) => {
    const images = [...files].filter(file => file.type.startsWith('image/'))
      .map((file): Shot => ({ id: uid(), kind: 'image', url: URL.createObjectURL(file), name: file.name || 'Pasted image' }))
    if (images.length) onShots([...shots, ...images].slice(0, 8))
    return images.length > 0
  }
  const ready = !!value.trim() || shots.length > 0

  return <Capsule mode="compose">
    {shots.length > 0 && <div className="fx-attached">
      {shots.map(shot => <span key={shot.id}>
        <ShotView shot={shot} />
        <button type="button" aria-label="Remove image" onClick={() => onShots(shots.filter(item => item !== shot))}>
          <X size={11} strokeWidth={2.5} aria-hidden /></button>
      </span>)}
    </div>}
    <form className="fx-compose" onSubmit={event => { event.preventDefault(); if (ready) onSend() }}>
      <IconButton icon={Plus} label="Attach images" onClick={() => picker.current!.click()} />
      <input ref={picker} type="file" accept="image/*" multiple hidden
        onChange={event => { add(event.target.files ?? []); event.target.value = '' }} />
      <textarea ref={field} rows={1} value={value} placeholder={placeholder} aria-label={label}
        onChange={event => onChange(event.target.value)}
        onPaste={event => { if (add(event.clipboardData.files)) event.preventDefault() }}
        onKeyDown={event => {
          // WebKit clears isComposing before the Return that confirms a composition.
          if (event.key !== 'Enter' || event.shiftKey || event.nativeEvent.isComposing || event.keyCode === 229) return
          event.preventDefault()
          if (ready) onSend()
        }} />
      <IconButton icon={Mic} label="Dictate" onClick={onMic} />
      {live && !ready
        ? <button type="button" className="fx-send" aria-label="Stop" title="Stop" data-testid="stop" onClick={onStop}>
          <Square size={11} strokeWidth={0} fill="currentColor" aria-hidden /></button>
        : <button type="submit" className="fx-send" aria-label="Send" title="Send" data-testid="send" disabled={!ready}>
          <ArrowUp size={17} strokeWidth={2.25} aria-hidden /></button>}
    </form>
  </Capsule>
}

export type Voice = 'consent' | 'call' | 'dictation'

export const VOICE_TITLES: Record<Voice, string> = { consent: 'Ask what was said', call: 'Listening to the call', dictation: 'Listening to you' }

const BARS = 36
const LIMIT = 60
export const clock = (seconds: number) => `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`

// Speech comes in phrases: a slow envelope with syllables on top.
const loudness = (t: number) => {
  const phrase = Math.max(0, Math.sin(t * 0.9) + 0.45 * Math.sin(t * 0.37 + 1))
  const syllable = 0.55 + 0.45 * Math.abs(Math.sin(t * 5.3) * Math.cos(t * 2.1))
  return 0.1 + 0.9 * Math.min(1, phrase * syllable)
}

function Bars({ active }: { active: boolean }) {
  const host = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const bars = [...host.current!.children] as HTMLElement[]
    const paint = (t: number) => bars.forEach((bar, index) => {
      bar.style.transform = `scaleY(${active ? loudness(t - (BARS - index) * 0.09).toFixed(3) : 0.1})`
    })
    if (!active || matchMedia('(prefers-reduced-motion: reduce)').matches) return paint(6)
    let frame = 0
    const start = performance.now()
    const tick = (now: number) => {
      paint(6 + (now - start) / 1000)
      frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [active])
  return <div ref={host} className="fx-bars" aria-hidden>{Array.from({ length: BARS }, (_, index) => <i key={index} />)}</div>
}

export function Island({ voice, app, keys, onVoice, onCancel, onDone }: {
  voice: Voice
  app: string
  keys: string
  onVoice: (voice: Voice) => void
  onCancel: (reason: 'cancelled' | 'limit') => void
  onDone: (voice: 'call' | 'dictation', length: string) => void
}) {
  const [seconds, setSeconds] = useState(0)
  const recording = voice !== 'consent'
  useEffect(() => {
    setSeconds(0)
    if (!recording) return
    const start = Date.now()
    const timer = setInterval(() => setSeconds(Math.floor((Date.now() - start) / 1000)), 200)
    return () => clearInterval(timer)
  }, [voice, recording])
  useEffect(() => { if (seconds >= LIMIT) onCancel('limit') }, [seconds, onCancel])
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') onCancel('cancelled') }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onCancel])
  const { title, caption, action } = {
    consent: { title: `Record ${app} audio?`, caption: 'Tell the people on the call first. Your microphone stays off.', action: 'Start recording' },
    call: { title: `${app} audio`, caption: 'Clips stop at one minute.', action: 'Send' },
    dictation: { title: 'Your microphone', caption: 'The text goes into your draft so you can review it.', action: 'Transcribe' },
  }[voice]
  return <Capsule mode="voice">
    <section className="fx-island" data-voice={voice} aria-label="Voice">
      <Segments label="Voice mode" testId="voice" value={voice} onChange={onVoice} options={[
        { value: 'consent', label: 'Consent' }, { value: 'call', label: 'Live call' }, { value: 'dictation', label: 'Dictation' },
      ]} />
      <div className="fx-signal">
        <span className="fx-pulse" data-on={recording || undefined} aria-hidden />
        <strong>{title}</strong>
        <Bars active={recording} />
        <time role="timer">{clock(seconds)}</time>
      </div>
      <p>{voice === 'call' && keys && <><Keys value={keys} /><span>sends it.</span></>}<span>{caption}</span></p>
      <div className="fx-pair">
        <button type="button" className="fx-pill" onClick={() => onCancel('cancelled')}>Cancel</button>
        <button type="button" className="fx-pill solid" data-testid="voice-go"
          onClick={() => voice === 'consent' ? onVoice('call') : onDone(voice, clock(Math.max(1, seconds)))}>{action}</button>
      </div>
    </section>
  </Capsule>
}
