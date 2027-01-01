import type { OnboardingStep, SettingsCommand, SettingsDraftPatch, SettingsState, SettingsTab } from '../bridge/types'
import { sendSettings } from '../lib/bridge'
import { createStore, share } from '../lib/store'

export const settingsStore = createStore<SettingsState | null>(null)

type Update = Extract<SettingsCommand, { type: 'updateDraft' | 'setTab' | 'setOnboardingStep' }>
type PendingUpdate = Update & { seq: number }

let serverState: SettingsState | null = null
let nextSeq = 0
const pending: PendingUpdate[] = []
const knownKeys = new Map<string, boolean>()

const keyBase = (base: string) => base.trim()

// A snapshot can include several edits, or arrive while newer edits are still in flight.
function project() {
  if (!serverState) return
  const projected = { ...serverState }
  for (const update of pending) {
    switch (update.type) {
      case 'updateDraft': projected.draft = { ...projected.draft, ...update.patch }; break
      case 'setTab': projected.activeTab = update.tab; break
      case 'setOnboardingStep': projected.onboardingStep = update.step; break
    }
  }
  const targetBase = keyBase(projected.draft.base)
  if (targetBase !== keyBase(serverState.draft.base)) {
    projected.hasStoredApiKey = knownKeys.get(targetBase) ?? false
  }
  settingsStore.set(share(settingsStore.get(), projected))
}

export function setState(incoming: SettingsState) {
  if (serverState && incoming.version < serverState.version) return
  const applied = incoming.appliedSeq ?? 0
  while (pending.length && applied >= pending[0].seq) pending.shift()
  serverState = incoming
  knownKeys.set(keyBase(incoming.draft.base), incoming.hasStoredApiKey)
  nextSeq = Math.max(nextSeq, applied)
  project()
}

async function submit(update: Update) {
  const command = { ...update, seq: ++nextSeq }
  pending.push(command)
  project()
  // The bridge maps a rejected message to undefined. Swift can also refuse it explicitly.
  if (await sendSettings(command) === true) return
  const index = pending.indexOf(command)
  if (index >= 0) {
    pending.splice(index, 1)
    project()
  }
}

export const write = (patch: SettingsDraftPatch) => submit({ type: 'updateDraft', patch })
export const choose = (patch: SettingsDraftPatch) => { void write(patch) }
export const openTab = (tab: SettingsTab) => { void submit({ type: 'setTab', tab }) }
export const openStep = (step: OnboardingStep) => { void submit({ type: 'setOnboardingStep', step }) }
