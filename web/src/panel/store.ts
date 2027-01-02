import { flushSync } from 'react-dom'
import type { PaneId, PanelState, QuickState, ResearchState, StreamDeltaPayload } from '../bridge/types'
import { keepingScroll } from '../lib/scroll'
import { createStore, share, type Store } from '../lib/store'

export interface PanelView {
  state: PanelState
  // Changes when Swift replaces one Research conversation with another.
  researchKey: number
}

export const panelStore = createStore<PanelView | null>(null)
export const streams: Record<PaneId, Store<string>> = { quick: createStore(''), research: createStore('') }

type LevelListener = (level: number) => void
const levelListeners: Record<PaneId, Set<LevelListener>> = { quick: new Set(), research: new Set() }

export function subscribeAudioLevel(target: PaneId, listener: LevelListener) {
  levelListeners[target].add(listener)
  return () => { levelListeners[target].delete(listener) }
}

export function setAudioLevel(target: PaneId, level: number) {
  if (!Number.isFinite(level)) return
  const clamped = Math.max(0, Math.min(1, level))
  for (const listener of levelListeners[target]) listener(clamped)
}

// The turn being answered, which is not yet part of `messages`.
export function liveTurn(quick: QuickState) {
  if (quick.audio?.active && !quick.isStreaming) return false
  return quick.isStreaming || (quick.busy && quick.regeneratingIndex === null &&
    (!!quick.pendingUserText || quick.pendingPreviews.length > 0))
}

// A new turn scrolls to the end. A finished one must not move the reader, even
// though Swift may bump the revision when it joins the history.
function quickStartedFresh(before: QuickState, after: QuickState) {
  const wasLive = liveTurn(before)
  // Capture and the answer share a revision. The turn appears when its pixels arrive.
  if (before.revision === after.revision) return !wasLive && liveTurn(after)
  if (wasLive && !liveTurn(after) && after.messages.length === before.messages.length + 1 &&
      after.messages.at(-1)!.userText === before.pendingUserText) return false
  return true
}

function researchStartedFresh(before: ResearchState, after: ResearchState) {
  return after.messages.length !== before.messages.length || after.messages.at(-1)?.id !== before.messages.at(-1)?.id
}

const sameResearch = (before: ResearchState, after: ResearchState) => before.conversationId === after.conversationId

// Switching a version replaces the turns after it, but the reader stays on the one they clicked.
function researchChange(before: ResearchState, after: ResearchState) {
  const anchor = before.version === after.version ? -1 : after.anchorIndex
  return { fresh: anchor < 0 && researchStartedFresh(before, after), anchor }
}

export function setState(incoming: PanelState) {
  const view = panelStore.get()
  const state = share(view?.state, incoming)
  const before = view?.state
  let researchKey = view?.researchKey ?? 0
  if (state.research && (!before?.research || !sameResearch(before.research, state.research))) researchKey++
  const replaced = researchKey !== view?.researchKey
  keepingScroll(() => flushSync(() => {
    streams.quick.set(state.quick.streamingAnswer)
    streams.research.set(state.research?.messages.at(-1)?.answer ?? '')
    if (state !== before || replaced) panelStore.set({ state, researchKey })
  }), {
    quick: before && {
      fresh: quickStartedFresh(before.quick, state.quick),
      anchor: before.quick.revision === state.quick.revision ? -1 : state.quick.anchorIndex,
    },
    ...(before?.research && state.research && !replaced &&
      { research: researchChange(before.research, state.research) }),
  })
}

export function setStreamText({ target, revision, text }: StreamDeltaPayload) {
  const state = panelStore.get()?.state
  if (!state) return
  // A chunk that left Swift before the last full state belongs to another turn.
  if (target === 'quick') {
    if (revision !== state.quick.revision || !liveTurn(state.quick)) return
  } else if (state.research?.phase !== 'running' || revision < state.research.version) return
  keepingScroll(() => flushSync(() => streams[target].set(text)), { [target]: { fresh: false } })
}
