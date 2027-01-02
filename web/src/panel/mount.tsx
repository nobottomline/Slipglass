import { createRoot } from 'react-dom/client'
import { prepareWindow } from '../lib/hooks'
import { exposeRenderer, loadMathFonts } from '../lib/markdown'
import { PanelApp } from './panel-app'
import { setAudioLevel, setState, setStreamText } from './store'

export function mountPanel(root: HTMLElement) {
  loadMathFonts()
  exposeRenderer()
  prepareWindow()
  window.slipglassPanel = { setState, setStreamText, setAudioLevel }
  createRoot(root).render(<PanelApp />)
}
