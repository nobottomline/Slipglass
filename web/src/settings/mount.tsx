import { createRoot } from 'react-dom/client'
import { prepareWindow } from '../lib/hooks'
import { SettingsApp } from './settings-app'
import { setState } from './store'

export function mountSettings(root: HTMLElement) {
  prepareWindow()
  window.slipglassSettings = { setState }
  createRoot(root).render(<SettingsApp />)
}
