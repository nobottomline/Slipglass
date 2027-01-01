import { Moon, RotateCcw, Sun } from 'lucide-react'
import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { SlipglassMark } from '../components/slipglass-mark'
import { Button } from '../components/ui/button'
import { Select } from '../components/ui/select'
import { Tabs, TabsList, TabsTrigger } from '../components/ui/tabs'
import { useWidth } from '../lib/hooks'
import { CLOSE, OPEN } from './mock-panel'
import { SCENARIOS, WIDTHS, type FrameEvent, type HostEvent, type Scenario, type Step } from './scenarios'

type Mode = 'live' | 'compare'
type Theme = 'light' | 'dark'

function useStored<T extends string>(key: string, fallback: T, allowed: readonly string[]) {
  const [value, setValue] = useState<T>(() => {
    const saved = new URLSearchParams(location.search).get(key)
    return saved && allowed.includes(saved) ? saved as T : fallback
  })
  return [value, (next: T) => {
    setValue(next)
    const url = new URL(location.href)
    url.searchParams.set(key, next)
    history.replaceState(null, '', url)
  }] as const
}

const COMPACT = 420
const WIDE = 840
// Below this the panel shows one pane at a time and has nothing to gain from a wider window.
const SPLIT = 674

// The real app in its own viewport, scaled down only when the screen is too small for it.
function Window({ scenario, step, theme, width, height, scale, room, onNote }: {
  scenario: Scenario
  step: Step
  theme: Theme
  width: number
  height: number
  scale: number
  // How wide the window may grow before it leaves the stage.
  room: number
  onNote: (text: string) => void
}) {
  const frame = useRef<HTMLIFrameElement>(null)
  const box = useRef<HTMLDivElement>(null)
  const offset = useRef({ x: 0, y: 0 })
  const [src] = useState(() => `/frame.html?app=${scenario.app}&step=${step.id}&theme=${theme}`)
  const tell = (event: HostEvent) => frame.current!.contentWindow!.postMessage(event, location.origin)
  useEffect(() => tell({ kind: 'theme', theme }), [theme])

  // As in the app, the page takes its new width in one step and only the frame around
  // it moves. Quick has already published its compact width when the page grows.
  const [native, setNative] = useState<{ page: number; frame: number; ms: number } | null>(null)
  useEffect(() => setNative(null), [width])
  const page = native?.page ?? width
  const reframe = useRef((_wide: boolean) => {})
  const shrink = useRef<ReturnType<typeof setTimeout>>(undefined)
  useEffect(() => () => clearTimeout(shrink.current), [])
  reframe.current = wide => {
    clearTimeout(shrink.current)
    const to = wide ? Math.min(Math.max(WIDE, page * 2), Math.floor(room)) : native ? width : Math.min(COMPACT, page)
    if (wide ? to < SPLIT || to <= page : page < SPLIT) return tell({ kind: 'reframed', from: page, to: page })
    const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches
    setNative({ page: wide ? to : page, frame: to, ms: reduce ? 0 : wide ? OPEN : CLOSE })
    if (!wide) shrink.current = setTimeout(() => setNative({ page: to, frame: to, ms: 0 }), CLOSE)
    requestAnimationFrame(() => tell({ kind: 'reframed', from: page, to }))
  }
  useEffect(() => {
    const listen = (event: MessageEvent<FrameEvent>) => {
      if (event.origin !== location.origin || event.source !== frame.current?.contentWindow) return
      if (event.data.kind === 'note') onNote(event.data.text)
      if (event.data.kind === 'reframe') reframe.current(event.data.wide)
      if (event.data.kind === 'move') {
        offset.current.x += event.data.x * scale
        offset.current.y += event.data.y * scale
        box.current!.style.translate = `${offset.current.x}px ${offset.current.y}px`
      }
    }
    window.addEventListener('message', listen)
    return () => window.removeEventListener('message', listen)
  }, [onNote, scale])
  return <div ref={box} className="relative" style={{ width: width * scale, height: height * scale }}>
    <div className="absolute top-0 left-0 origin-top-left overflow-hidden rounded-[15px] bg-tray shadow-[0_0_0_0.5px_var(--color-edge),0_18px_50px_-12px_#0000004d]"
      style={{ width: native?.frame ?? width, height, scale: String(scale), transition: native?.ms ? `width ${native.ms}ms var(--ease-snap)` : undefined }}>
      <iframe ref={frame} src={src} title={`Slipglass, ${scenario.label}`} data-testid="window" className="block" style={{ width: page, height, colorScheme: theme }} />
    </div>
  </div>
}

function Before({ name, label, limit }: { name: string; label: string; limit: number }) {
  const [size, setSize] = useState<{ w: number; h: number } | null>(null)
  // Everything was captured at 1x except this one, which includes the wallpaper.
  const density = name === 'hero-split' ? 2 : 1
  return <img key={name} src={`/before/${name}.png`} alt={`Previous version, ${label}`} data-testid="before"
    onLoad={event => setSize({ w: event.currentTarget.naturalWidth / density, h: event.currentTarget.naturalHeight / density })}
    className="block h-auto rounded-[15px] shadow-[0_18px_50px_-12px_#0000004d]"
    style={{ width: size ? Math.min(size.w, limit) : undefined, visibility: size ? 'visible' : 'hidden' }} />
}

export function ShowcaseApp() {
  const [mode, setMode] = useStored<Mode>('mode', 'compare', ['live', 'compare'])
  const [id, setId] = useStored<string>('screen', 'split', SCENARIOS.map(item => item.id))
  const [theme, setTheme] = useStored<Theme>('theme', matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light', ['light', 'dark'])
  const scenario = SCENARIOS.find(item => item.id === id)!
  const [stepId, setStepId] = useStored<string>('step', scenario.steps[0].id, SCENARIOS.flatMap(item => item.steps.map(step => step.id)))
  const step = scenario.steps.find(item => item.id === stepId) ?? scenario.steps[0]
  // Null until a width is chosen by hand.
  const [picked, setPicked] = useState<number | null>(null)
  const [run, setRun] = useState(0)
  const [note, setNote] = useState('')
  const [stage, room] = useWidth<HTMLDivElement>()

  useLayoutEffect(() => {
    document.documentElement.classList.remove('light', 'dark')
    document.documentElement.classList.add(theme)
  }, [theme])
  useEffect(() => {
    if (!note) return
    const timer = setTimeout(() => setNote(''), 3200)
    return () => clearTimeout(timer)
  }, [note])

  const open = (next: string) => {
    const target = SCENARIOS.find(item => item.id === next)!
    setId(next)
    setStepId(target.steps[0].id)
    setPicked(null)
  }
  // A phone opens the panel at its narrowest, which fits unscaled. A split window would be unreadable there.
  const width = picked ?? (room < 520 && scenario.app === 'panel' ? WIDTHS[0] : scenario.width)
  const before = theme === 'dark' && step.beforeDark ? step.beforeDark : step.before
  // Two columns need room for both windows. Otherwise they stack.
  const usable = room - (room < 640 ? 24 : 64)
  const columns = mode === 'compare' && usable >= 760
  const slot = columns ? (usable - 32) / 2 : usable
  const scale = Math.min(1, slot / width)
  const caption = 'mb-2.5 text-sm font-medium text-soft'

  return <div className="flex h-full flex-col bg-[light-dark(#dfe3e8,#26292e)]">
    <header className="flex shrink-0 flex-wrap items-center gap-x-3 gap-y-2 border-b border-line bg-sheet px-3 py-2">
      <div className="flex items-center gap-2 pr-1">
        <SlipglassMark className="text-accent" />
        <h1 className="font-semibold tracking-[-0.01em]">Slipglass</h1>
      </div>
      <Tabs value={mode} onValueChange={value => setMode(value as Mode)}>
        <TabsList aria-label="View" count={2} index={mode === 'compare' ? 0 : 1}>
          <TabsTrigger value="compare">Before and after</TabsTrigger>
          <TabsTrigger value="live">After only</TabsTrigger>
        </TabsList>
      </Tabs>
      <Select label="Screen" testId="screen" className="w-[218px]" value={id} onChange={open}
        options={SCENARIOS.map(item => ({ value: item.id, label: item.label }))} />
      <Tabs value={String(width)} onValueChange={value => setPicked(Number(value))}>
        <TabsList aria-label="Window width" count={WIDTHS.length} index={WIDTHS.indexOf(width)}>
          {WIDTHS.map(value => <TabsTrigger key={value} value={String(value)} className="px-2 tabular-nums">{value}</TabsTrigger>)}
        </TabsList>
      </Tabs>
      <div className="ml-auto flex items-center gap-1.5">
        <Button onClick={() => setRun(run + 1)}><RotateCcw size={14} strokeWidth={1.75} aria-hidden />Restart</Button>
        <Button className="w-[76px]" aria-label={theme === 'dark' ? 'Switch to light' : 'Switch to dark'}
          onClick={() => setTheme(theme === 'dark' ? 'light' : 'dark')}>
          {theme === 'dark' ? <Moon size={14} strokeWidth={1.75} aria-hidden /> : <Sun size={14} strokeWidth={1.75} aria-hidden />}
          {theme === 'dark' ? 'Dark' : 'Light'}
        </Button>
      </div>
    </header>
    <div ref={stage} className="min-h-0 flex-1 overflow-x-hidden overflow-y-auto">
      <div className="flex min-h-full flex-col items-center px-3 py-5 sm:px-8 sm:py-7">
        <div className="mb-5 flex h-7 max-w-full items-center gap-1 overflow-x-auto [scrollbar-width:none]" role="group" aria-label="State">
          {scenario.steps.length > 1 && scenario.steps.map(item => <Button key={item.id} size="sm" variant="ghost"
            aria-pressed={item.id === step.id} onClick={() => setStepId(item.id)}>{item.label}</Button>)}
        </div>
        <div className={columns ? 'flex w-full items-start justify-center gap-8' : 'flex w-full flex-col items-center gap-8'}>
          {mode === 'compare' && <figure className="flex min-w-0 flex-col items-center">
            <figcaption className={caption}>Before{step.beforeNote && <span className="font-normal"> · {step.beforeNote}</span>}</figcaption>
            {before ? <Before name={before} label={step.label} limit={slot} />
              : <p data-testid="no-before" style={{ width: width * scale, height: columns ? scenario.height * scale : 96 }}
                className="grid place-items-center rounded-[15px] border border-dashed border-edge px-6 text-center text-soft">
                No previous screenshot for this screen
              </p>}
          </figure>}
          <figure className="flex min-w-0 flex-col items-center">
            {mode === 'compare' && <figcaption className={caption}>After: Focus<span className="font-normal"> · live, try it</span></figcaption>}
            <Window key={`${id}/${step.id}/${run}`} scenario={scenario} step={step} theme={theme} width={width}
              height={scenario.height} scale={scale} room={((columns ? slot : room) + width * scale) / 2 / scale - 12} onNote={setNote} />
          </figure>
        </div>
      </div>
    </div>
    <div role="status" className="pointer-events-none fixed inset-x-0 bottom-5 flex justify-center px-4">
      {note && <p className="rounded-full bg-float px-4 py-2 shadow-pop motion-safe:animate-fade-in">{note}</p>}
    </div>
  </div>
}
