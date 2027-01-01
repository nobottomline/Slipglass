export type FrameEvent =
  | { kind: 'note'; text: string }
  | { kind: 'move'; x: number; y: number }
  | { kind: 'reframe'; wide: boolean }

// The showcase answers a reframe once the page has its new width.
export type HostEvent =
  | { kind: 'theme'; theme: 'light' | 'dark' }
  | { kind: 'reframed'; from: number; to: number }

export interface Step {
  id: string
  label: string
  // Left out when the previous build was never captured on this screen.
  before?: string
  beforeDark?: string
  // Says how the capture differs when it shows a related state.
  beforeNote?: string
}

export interface Scenario {
  id: string
  label: string
  app: 'panel' | 'settings'
  width: number
  height: number
  steps: Step[]
}

// `before` is a capture of the previous build. Dark is used when one exists.
export const SCENARIOS: Scenario[] = [
  { id: 'split', label: 'Split: graph and math', app: 'panel', width: 860, height: 600, steps: [
    { id: 'split', label: 'Quick and Research', before: 'research', beforeDark: 'hero-split' },
  ] },
  { id: 'empty', label: 'Quick: empty and first steps', app: 'panel', width: 420, height: 500, steps: [
    { id: 'empty', label: 'Empty' },
    { id: 'thread', label: 'Conversation', before: 'versions' },
    { id: 'denied', label: 'Error' },
  ] },
  { id: 'draft', label: 'Quick: pages and steering', app: 'panel', width: 420, height: 500, steps: [
    { id: 'draft', label: 'Draft', before: 'quick-draft' },
    { id: 'steer', label: 'Answering', before: 'quick-sent', beforeNote: 'Closest screen, after the answer finished' },
    { id: 'stopped', label: 'Stopped' },
  ] },
  { id: 'voice', label: 'Quick: call audio', app: 'panel', width: 420, height: 500, steps: [
    { id: 'recording', label: 'System audio', before: 'recording' },
    { id: 'recording-app', label: 'One app', before: 'recording' },
    { id: 'dictation', label: 'Dictation', before: 'recording', beforeNote: 'Closest screen, a call recording' },
  ] },
  { id: 'research', label: 'Research: files and citations', app: 'panel', width: 860, height: 600, steps: [
    { id: 'course', label: 'Indexing, then answering', before: 'research-steer', beforeNote: 'Closest screen, a different question' },
    { id: 'answered', label: 'Answered', before: 'research', beforeDark: 'research-dark' },
    { id: 'folders', label: 'Several folders' },
    { id: 'partial', label: 'One missing' },
    { id: 'documents', label: 'Documents' },
    { id: 'start', label: 'Start', before: 'research-start' },
    { id: 'blocked', label: 'Folder missing' },
  ] },
  { id: 'page', label: 'Research: source page', app: 'panel', width: 860, height: 600, steps: [
    { id: 'answered', label: 'Click a citation', before: 'research-page' },
  ] },
  { id: 'narrow', label: 'Narrow window', app: 'panel', width: 334, height: 500, steps: [
    { id: 'answered', label: 'Research' },
    { id: 'folders', label: 'Several folders' },
    { id: 'partial', label: 'One missing' },
    { id: 'thread', label: 'Quick', before: 'versions', beforeDark: 'actions-dark' },
    { id: 'empty', label: 'Empty' },
  ] },
  { id: 'onboarding', label: 'Onboarding', app: 'settings', width: 580, height: 540, steps: [
    { id: 'setup', label: 'Permissions' },
    { id: 'setup-waiting', label: 'Waiting for access' },
    { id: 'setup-mic', label: 'Microphone off' },
    { id: 'setup-provider', label: 'Provider' },
    { id: 'setup-api', label: 'Your own API' },
  ] },
  { id: 'settings', label: 'Settings', app: 'settings', width: 580, height: 540, steps: [
    { id: 'overview', label: 'Overview', before: 'setup', beforeDark: 'setup-dark' },
    { id: 'access', label: 'No access', before: 'setup', beforeDark: 'setup-dark', beforeNote: 'Closest screen, access allowed' },
    { id: 'answers', label: 'Codex', before: 'answers', beforeDark: 'answers-dark' },
    { id: 'api', label: 'API', before: 'api-settings' },
    { id: 'research', label: 'Research', before: 'research-settings' },
    { id: 'folders-empty', label: 'No folders' },
    { id: 'folders-indexing', label: 'Indexing' },
    { id: 'folders-partial', label: 'Folder missing' },
    { id: 'shortcuts', label: 'Shortcuts', before: 'keys' },
    { id: 'conflict', label: 'Conflict', before: 'keys', beforeNote: 'Closest screen, no conflict' },
    { id: 'sharing', label: 'Sharing' },
  ] },
]

export const WIDTHS = [334, 420, 580, 680, 860]
