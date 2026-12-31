// One LumaKey window inside the showcase. It runs the same code as the app with a mock bridge.
import 'katex/dist/katex.min.css'
import './preview.css'
import { mountPanel } from '../panel/mount'
import { mountSettings } from '../settings/mount'
import { MockPanel } from './mock-panel'
import { MockSettings } from './mock-settings'
import type { FrameEvent } from './scenarios'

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
window.addEventListener('message', event => {
  if (event.origin === location.origin && event.data?.kind === 'theme') setTheme(event.data.theme)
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
const mock = isSettings ? new MockSettings(step, notify) : new MockPanel(step, notify)
Object.defineProperty(window, 'webkit', {
  configurable: true,
  value: {
    messageHandlers: isSettings ? { lumaSettings: bridge((mock as MockSettings).handle) } : { lumaPanel: bridge((mock as MockPanel).handle) },
  },
})
if (isSettings) {
  mountSettings(root)
  mock.start()
} else {
  mountPanel(root)
  void window.mathReady!.then(() => mock.start())
}
