import type { ComponentType } from 'react'

export type ExploreScreen = 'empty' | 'quick' | 'split' | 'recording' | 'settings'
export type ExploreTheme = 'light' | 'dark'

export interface ConceptProps {
  screen: ExploreScreen
  theme: ExploreTheme
  width: number
  height: number
  onScreenChange: (screen: ExploreScreen) => void
  onNote: (text: string) => void
}

export interface ConceptMeta {
  id: 'canvas' | 'command' | 'focus'
  name: string
  tagline: string
  summary: string
  highlights: string[]
  Component: ComponentType<ConceptProps>
}

export const EXPLORE_SCREENS: { id: ExploreScreen; label: string; width: number; height: number }[] = [
  { id: 'split', label: 'Split: Quick + Research', width: 860, height: 600 },
  { id: 'quick', label: 'Quick answer', width: 420, height: 520 },
  { id: 'empty', label: 'Empty & first launch', width: 420, height: 500 },
  { id: 'recording', label: 'Call & Dictation', width: 420, height: 500 },
  { id: 'settings', label: 'Settings', width: 620, height: 540 },
]
