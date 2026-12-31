import { ArrowLeft, Columns3, Moon, RotateCcw, Sun } from 'lucide-react'
import { useCallback, useEffect, useLayoutEffect, useState } from 'react'
import { LumaMark } from '../components/luma-mark'
import { Button } from '../components/ui/button'
import { Select } from '../components/ui/select'
import { Tabs, TabsList, TabsTrigger } from '../components/ui/tabs'
import { useWidth } from '../lib/hooks'
import { canvasConcept } from './canvas'
import { commandConcept } from './command'
import { focusConcept } from './focus'
import { EXPLORE_SCREENS, type ConceptMeta, type ExploreScreen, type ExploreTheme } from './types'

const CONCEPTS: ConceptMeta[] = [canvasConcept, commandConcept, focusConcept]
const WIDTHS = [334, 420, 620, 860] as const
type Selection = ConceptMeta['id'] | 'all'

function useParam<T extends string>(key: string, fallback: T, allowed: readonly string[]) {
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

function FramedConcept({
  concept,
  screen,
  theme,
  width,
  height,
  scale,
  run,
  onScreenChange,
  onNote,
}: {
  concept: ConceptMeta
  screen: ExploreScreen
  theme: ExploreTheme
  width: number
  height: number
  scale: number
  run: number
  onScreenChange: (screen: ExploreScreen) => void
  onNote: (text: string) => void
}) {
  const Component = concept.Component
  const radius = concept.id === 'focus' ? 20 : 15
  const frameBorder = theme === 'dark' ? 'rgba(255,255,255,0.12)' : 'rgba(20,31,28,0.14)'
  const frameShadow = theme === 'dark'
    ? '0 22px 60px -14px rgba(0,0,0,0.72), 0 0 0 0.5px rgba(255,255,255,0.06)'
    : '0 20px 54px -14px rgba(15,23,42,0.20), 0 0 0 0.5px rgba(15,23,42,0.06)'

  return (
    <div className="relative shrink-0" style={{ width: Math.floor(width * scale), height: Math.floor(height * scale) }}>
      <div
        data-testid={`concept-frame-${concept.id}`}
        style={{
          width,
          height,
          transform: scale < 1 ? `scale(${scale})` : undefined,
          transformOrigin: 'top left',
          borderRadius: radius,
          border: `1px solid ${frameBorder}`,
          boxShadow: frameShadow,
          overflow: 'hidden',
          colorScheme: theme,
        }}
      >
        {/* Keyed only by concept + restart run so user edits persist when switching screens. */}
        <Component
          key={`${concept.id}/${run}`}
          screen={screen}
          theme={theme}
          width={width}
          height={height}
          onScreenChange={onScreenChange}
          onNote={onNote}
        />
      </div>
    </div>
  )
}

export function ExploreApp() {
  const [selection, setSelection] = useParam<Selection>('concept', 'canvas', ['canvas', 'command', 'focus', 'all'])
  const [screen, setScreen] = useParam<ExploreScreen>('screen', 'split', EXPLORE_SCREENS.map(s => s.id))
  const [theme, setTheme] = useParam<ExploreTheme>(
    'theme',
    matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light',
    ['light', 'dark'],
  )
  const [pickedWidth, setPickedWidth] = useState<number | null>(null)
  const [run, setRun] = useState(0)
  const [note, setNote] = useState('')
  const [stageRef, room] = useWidth<HTMLDivElement>()

  const screenMeta = EXPLORE_SCREENS.find(s => s.id === screen) ?? EXPLORE_SCREENS[0]
  const activeConcept = CONCEPTS.find(c => c.id === selection) ?? CONCEPTS[0]

  useLayoutEffect(() => {
    document.documentElement.classList.remove('light', 'dark')
    document.documentElement.classList.add(theme)
  }, [theme])

  useEffect(() => {
    if (!note) return
    const timer = window.setTimeout(() => setNote(''), 3200)
    return () => clearTimeout(timer)
  }, [note])

  const handleNote = useCallback((text: string) => setNote(text), [])

  const handleScreen = useCallback((next: ExploreScreen) => {
    setScreen(next)
    setPickedWidth(null)
  }, [setScreen])

  const isPhone = room > 0 && room < 520
  const usable = Math.max(280, Math.min(room, 1600) - (room < 640 ? 24 : 56))
  const singleWidth = pickedWidth ?? (isPhone ? 334 : screenMeta.width)
  const singleScale = Math.min(1, usable / singleWidth)

  const threeUp = selection === 'all' && usable >= 1060
  const twoUp = selection === 'all' && !threeUp && usable >= 740
  const colCount = threeUp ? 3 : twoUp ? 2 : 1
  const colGap = 24
  const colSlot = (usable - colGap * (colCount - 1)) / colCount
  const galleryWidth = pickedWidth ?? (isPhone ? 334 : screen === 'split' && colCount > 1 ? 680 : Math.min(screenMeta.width, 460))
  const galleryHeight = screen === 'split' && colCount > 1 ? 560 : screenMeta.height
  const galleryScale = Math.min(1, colSlot / galleryWidth)

  return (
    <div className="flex h-full flex-col bg-fill text-ink">
      <header className="flex shrink-0 flex-wrap items-center gap-x-2.5 gap-y-2 border-b border-line bg-chrome px-3 py-2">
        <div className="flex items-center gap-2 pr-1">
          <LumaMark className="text-accent" />
          <h1 className="font-semibold tracking-[-0.01em]">LumaKey concepts</h1>
        </div>

        <Tabs value={selection} onValueChange={v => setSelection(v as Selection)}>
          <TabsList aria-label="Design direction">
            {CONCEPTS.map(c => (
              <TabsTrigger key={c.id} value={c.id} data-testid={`pick-${c.id}`}>{c.name}</TabsTrigger>
            ))}
            <TabsTrigger value="all" data-testid="pick-all" className="gap-1.5">
              <Columns3 size={13} strokeWidth={1.75} aria-hidden />
              Compare 3
            </TabsTrigger>
          </TabsList>
        </Tabs>

        <Select
          label="Screen"
          testId="explore-screen"
          className="w-[196px]"
          value={screen}
          onChange={v => handleScreen(v as ExploreScreen)}
          options={EXPLORE_SCREENS.map(s => ({ value: s.id, label: s.label }))}
        />

        <Tabs value={String(selection === 'all' ? galleryWidth : singleWidth)} onValueChange={v => setPickedWidth(Number(v))}>
          <TabsList aria-label="Window width">
            {WIDTHS.map(w => (
              <TabsTrigger key={w} value={String(w)} className="px-2 tabular-nums">{w}</TabsTrigger>
            ))}
          </TabsList>
        </Tabs>

        <div className="ml-auto flex items-center gap-1.5">
          <Button onClick={() => setRun(r => r + 1)} aria-label="Restart concept">
            <RotateCcw size={14} strokeWidth={1.75} aria-hidden />
            <span className="hidden sm:inline">Restart</span>
          </Button>
          <Button
            className="w-[74px]"
            aria-label={theme === 'dark' ? 'Switch to light' : 'Switch to dark'}
            onClick={() => setTheme(theme === 'dark' ? 'light' : 'dark')}
          >
            {theme === 'dark' ? <Moon size={14} strokeWidth={1.75} aria-hidden /> : <Sun size={14} strokeWidth={1.75} aria-hidden />}
            {theme === 'dark' ? 'Dark' : 'Light'}
          </Button>
          <Button asChild variant="ghost" className="text-soft">
            <a href={`/preview.html?theme=${theme}`}>
              <ArrowLeft size={14} strokeWidth={1.75} aria-hidden />
              <span className="hidden md:inline">Current v1</span>
            </a>
          </Button>
        </div>
      </header>

      <div ref={stageRef} className="min-h-0 flex-1 overflow-x-hidden overflow-y-auto">
        <div className="mx-auto flex min-h-full w-full max-w-[1600px] flex-col items-center px-3 py-5 sm:px-7 sm:py-6">
          {/* Quick screen pills */}
          <div className="mb-5 flex max-w-full items-center gap-1 overflow-x-auto [scrollbar-width:none]" role="group" aria-label="Screens">
            {EXPLORE_SCREENS.map(item => (
              <Button
                key={item.id}
                size="sm"
                variant="ghost"
                aria-pressed={item.id === screen}
                onClick={() => handleScreen(item.id)}
              >
                {item.label}
              </Button>
            ))}
          </div>

          {selection !== 'all' ? (
            <div className="flex w-full flex-col items-center gap-4">
              <div className="flex w-full max-w-[860px] flex-wrap items-baseline justify-between gap-x-4 gap-y-1.5 px-1">
                <div className="min-w-0">
                  <div className="flex items-baseline gap-2">
                    <h2 className="text-lg font-semibold tracking-[-0.015em] text-ink">{activeConcept.name}</h2>
                    <span className="text-sm text-soft">{activeConcept.tagline}</span>
                  </div>
                  <p className="mt-0.5 text-sm text-soft">{activeConcept.summary}</p>
                </div>
                <div className="flex flex-wrap gap-1.5">
                  {activeConcept.highlights.slice(0, 3).map(h => (
                    <span key={h} className="rounded-[6px] border border-line bg-chrome px-2 py-0.5 text-xs text-soft">
                      {h}
                    </span>
                  ))}
                </div>
              </div>

              <FramedConcept
                concept={activeConcept}
                screen={screen}
                theme={theme}
                width={singleWidth}
                height={screenMeta.height}
                scale={singleScale}
                run={run}
                onScreenChange={handleScreen}
                onNote={handleNote}
              />
            </div>
          ) : (
            <div
              className="grid w-full items-start justify-items-center gap-6"
              style={{ gridTemplateColumns: `repeat(${colCount}, minmax(0, 1fr))` }}
            >
              {CONCEPTS.map(concept => (
                <section key={concept.id} className="flex min-w-0 flex-col items-center gap-3">
                  <div className="flex w-full items-center justify-between gap-2 px-1" style={{ maxWidth: Math.floor(galleryWidth * galleryScale) }}>
                    <div className="min-w-0">
                      <h2 className="truncate text-base font-semibold tracking-[-0.01em] text-ink">{concept.name}</h2>
                      <p className="truncate text-xs text-soft">{concept.tagline}</p>
                    </div>
                    <Button size="sm" variant="outline" onClick={() => setSelection(concept.id)}>
                      Inspect
                    </Button>
                  </div>

                  <FramedConcept
                    concept={concept}
                    screen={screen}
                    theme={theme}
                    width={galleryWidth}
                    height={galleryHeight}
                    scale={galleryScale}
                    run={run}
                    onScreenChange={handleScreen}
                    onNote={handleNote}
                  />
                </section>
              ))}
            </div>
          )}
        </div>
      </div>

      <div role="status" className="pointer-events-none fixed inset-x-0 bottom-5 z-50 flex justify-center px-4">
        {note && <p className="rounded-[9px] bg-pop px-3 py-2 text-sm shadow-pop motion-safe:animate-fade-in">{note}</p>}
      </div>
    </div>
  )
}
