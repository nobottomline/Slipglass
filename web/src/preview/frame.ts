// One Slipglass window inside the showcase. It runs the same code as the app with a mock bridge.
import 'katex/dist/katex.min.css'
import './preview.css'
import { mountPanel } from '../panel/mount'
import { mountSettings } from '../settings/mount'
import { MockPanel } from './mock-panel'
import { MockSettings } from './mock-settings'
import type { FrameEvent, HostEvent } from './scenarios'

const query = new URLSearchParams(location.search)
const step = query.get('step') ?? 'empty'
const root = document.getElementById('root')!
const tell = (event: FrameEvent) => parent.postMessage(event, location.origin)
const notify = (text: string) => tell({ kind: 'note', text })

const setTheme = (theme: string) => {
  document.documentElement.classList.remove('light', 'dark')
  document.documentElement.classList.add(theme)
}
setTheme(query.get('theme') ?? 'light')
let reframed: ((sizes: { from: number; to: number } | null) => void) | undefined
window.addEventListener('message', (event: MessageEvent<HostEvent>) => {
  if (event.origin !== location.origin) return
  if (event.data?.kind === 'theme') setTheme(event.data.theme)
  if (event.data?.kind === 'reframed') reframed?.(event.data.from === event.data.to ? null : event.data)
})
// Opened on its own, the page has no window around it to resize.
const reframe = (wide: boolean) => parent === window ? Promise.resolve(null)
  : new Promise<{ from: number; to: number } | null>(resolve => {
    reframed = resolve
    tell({ kind: 'reframe', wide })
  })

function drag() {
  const move = (event: MouseEvent) => {
    if (!event.buttons) return stop()
    tell({ kind: 'move', x: event.movementX, y: event.movementY })
  }
  const stop = () => {
    window.removeEventListener('mousemove', move)
    window.removeEventListener('mouseup', stop)
  }
  window.addEventListener('mousemove', move)
  window.addEventListener('mouseup', stop)
}

const bridge = <T extends { type: string }>(handle: (command: T) => Promise<unknown>) => ({
  postMessage(command: T) {
    if (command.type === 'windowDrag') drag()
    return handle(command)
  },
})

// The app opens links in the browser and keeps the panel where it is.
document.addEventListener('click', event => {
  const link = (event.target as Element).closest('a')
  if (!link) return
  event.preventDefault()
  window.open(link.href, '_blank', 'noopener')
})

const isSettings = query.get('app') === 'settings'
const mock = isSettings ? new MockSettings(step, notify) : new MockPanel(step, notify, reframe)
Object.defineProperty(window, 'webkit', {
  configurable: true,
  value: {
    messageHandlers: isSettings ? { slipglassSettings: bridge((mock as MockSettings).handle) } : { slipglassPanel: bridge((mock as MockPanel).handle) },
  },
})
if (isSettings) {
  mountSettings(root)
  mock.start()
} else {
  mountPanel(root)
  void window.mathReady!.then(() => mock.start())
}
