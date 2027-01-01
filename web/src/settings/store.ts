import type { OnboardingStep, SettingsDraftPatch, SettingsState, SettingsTab } from '../bridge/types'
import { sendSettings } from '../lib/bridge'
import { createStore, share } from '../lib/store'

export const settingsStore = createStore<SettingsState | null>(null)

export function setState(incoming: SettingsState) {
  const current = settingsStore.get()
  if (current && incoming.version < current.version) return
  settingsStore.set(share(current, incoming))
}

// Controls move at once. Swift's next state confirms the value or puts it back.
export function choose(patch: SettingsDraftPatch) {
  const state = settingsStore.get()!
  settingsStore.set({ ...state, draft: { ...state.draft, ...patch } })
  void sendSettings({ type: 'updateDraft', patch })
}

// Text fields hold their own value, so an early echo cannot undo a keystroke.
// The promise settles once Swift has taken the edit.
export const write = (patch: SettingsDraftPatch) => sendSettings({ type: 'updateDraft', patch })

export function openTab(tab: SettingsTab) {
  const state = settingsStore.get()!
  if (state.activeTab !== tab) settingsStore.set({ ...state, activeTab: tab })
  void sendSettings({ type: 'setTab', tab })
}

export function openStep(step: OnboardingStep) {
  settingsStore.set({ ...settingsStore.get()!, onboardingStep: step })
  void sendSettings({ type: 'setOnboardingStep', step })
}
