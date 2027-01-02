import type { CourseFolderItem, LectureSource, PanelLayoutState, PanelState, QuickMessage, QuickState, ResearchMessage, ResearchState, SettingsState } from '../bridge/types'
import { circuitPage, problemPage } from './pages'

const graph = (spec: object) => '```plot\n' + JSON.stringify(spec) + '\n```'

export const INTERSECTIONS = String.raw`**The first positive solution** is \(x=\frac{\pi}{4}\).

At an intersection, \(\cos x\) can’t be zero because \(\sin x\) would be \(1\) or \(-1\). Divide both sides by \(\cos x\).

\[\sin x=\cos x\quad\Rightarrow\quad\tan x=1\]

Tangent repeats every \(\pi\), so each half turn gives another solution.

\[x=\frac{\pi}{4}+k\pi,\qquad k\in\mathbb{Z}.\]

**In one full turn**, the two intersections are

\[\left(\frac{\pi}{4},\frac{\sqrt2}{2}\right)\quad\text{and}\quad\left(\frac{5\pi}{4},-\frac{\sqrt2}{2}\right).\]`

export const CROSSINGS = String.raw`Both curves over a little more than one period:

${graph({ x: [-1, 7], y: [-1.35, 1.35], curves: ['sin(x)', 'cos(x)'], points: [[0.785398, 0.707107], [3.926991, -0.707107]] })}

The marked points sit half a period apart, at \(x\approx0.785\) and \(x\approx3.927\).`

const SHIFT = String.raw`Shifting sine left by \(\frac{\pi}{2}\) turns it into cosine:

\[\sin\!\left(x+\frac{\pi}{2}\right)=\cos x\]

The curves then coincide everywhere, so **every** \(x\) is an intersection. Shifting right gives \(-\cos x\), which meets \(\cos x\) only where both are zero:

\[x=\frac{\pi}{2}+k\pi\]

${graph({ x: [-1, 7], y: [-1.35, 1.35], curves: ['sin(x-pi/2)', 'cos(x)'], points: [[1.570796, 0], [4.712389, 0]] })}`

const POLE = String.raw`The graph has one vertical and one horizontal asymptote.

\[y=e^{\frac{1}{1-x}}\]

${graph({ x: [-4, 6], y: [-1, 7], curves: ['exp(1/(1-x))'], vertical: [1], horizontal: [1], points: [[1, 0, 'open'], [0, 2.71828]] })}

- As \(x\to1^-\) the exponent grows without bound, so \(y\to\infty\).
- As \(x\to1^+\) the exponent falls to \(-\infty\), so \(y\to0\). The point \((1,0)\) is not part of the graph.
- For large \(|x|\) the exponent approaches \(0\) and \(y\to1\).`

const ROOTS = String.raw`**Answer.** \(x_1=3,\; x_2=-\tfrac12\)

For \(2x^2-5x-3=0\), find the discriminant.

\[D=(-5)^2-4\cdot2\cdot(-3)=49\]

Substitute into the quadratic formula.

\[x_{1,2}=\frac{5\pm\sqrt{49}}{4}=\frac{5\pm7}{4}\]`

const NEGATIVE = String.raw`Use the minus sign in the quadratic formula.

\[x_2=\frac{5-7}{4}=\frac{-2}{4}=-\frac12\]

The numerator is negative and the denominator is positive.`

const CURRENT = String.raw`**Answer.** \(I\approx0.255\,\text{A}\)

Ohm’s law for a single resistor:

\[I=\frac{U}{R}=\frac{12\,\text{V}}{47\,\Omega}\approx0.255\,\text{A}\]

| Quantity | Value |
| --- | --- |
| Voltage | 12 V |
| Resistance | 47 Ω |
| Power | 3.06 W |

A resistor rated for \(\tfrac14\) W would overheat here. Pick one rated for 5 W.`

const STEERED = String.raw`For **variant 2** only:

\[\int_0^1 x\,e^{x}\,dx=\Big[x e^{x}-e^{x}\Big]_0^1=1\]

Integrate by parts with \(u=x\) and \(dv=e^x\,dx\).`

export const QUICK_REPLIES = [SHIFT, POLE, NEGATIVE, CURRENT]
export { STEERED }

export const SCORE = String.raw`The revised rule gives **a score of 40** for \(x=5\), \(y=4\) [D1:2].

\[K=7x-2y+13=7\cdot5-2\cdot4+13=40\]

With \(y=4\) fixed, the score is linear in \(x\):

${graph({ x: [-1, 8], y: [-4, 62], curves: ['7*x+5'], points: [[5, 40]] })}

The older table on the first page would have given 38, but the handout says the new rule replaces it [D1:1]. I checked the arithmetic with the [Python math module](https://docs.python.org/3/library/math.html).`

export const FOLLOWUP = String.raw`Yes. Solve \(7x-2y+13=0\) for the boundary [D1:2]:

\[y=\frac{7x+13}{2}\]

Any \(y\) above that line gives a negative score, which the handout records as **zero**. For \(x=5\) the score reaches zero at \(y=24\).`

export const SOURCES: LectureSource[] = [
  { document: 'D1', title: 'Scoring rules.pdf', page: 2, folder: 'Statistics' },
  { document: 'D1', title: 'Scoring rules.pdf', page: 1, folder: 'Statistics' },
]

// What the folder picker hands over, in order.
export const LIBRARY = [
  { id: 'stats', name: 'Statistics', files: 12, pages: 184 },
  { id: 'algebra', name: 'Linear Algebra', files: 9, pages: 212 },
  { id: 'labs', name: 'Physics labs and measurement protocols, autumn term', files: 31, pages: 96 },
  { id: 'notes', name: 'Lecture notes', files: 1, pages: 1 },
]
const plural = (count: number, noun: string) => `${count} ${noun}${count === 1 ? '' : 's'}`
export const counted = (files: number, pages: number) => `${plural(files, 'file')} · ${plural(pages, 'page')}`
export const folderItem = (id: string, status: CourseFolderItem['status'] = 'ready'): CourseFolderItem => {
  const { name, files, pages } = LIBRARY.find(item => item.id === id)!
  return { id, name, status, detail: {
    ready: counted(files, pages), indexing: 'Indexing…', unavailable: 'Folder unavailable', empty: 'No readable files',
  }[status] }
}
export const totals = (folders: CourseFolderItem[]) => {
  const ready = LIBRARY.filter(item => folders.some(({ id, status }) => id === item.id && status === 'ready'))
  return counted(ready.reduce((sum, item) => sum + item.files, 0), ready.reduce((sum, item) => sum + item.pages, 0))
}
export const STEPS = [
  'Listed files in the folder', 'Searched for “Kestrel score”', 'Read Scoring rules.pdf · p. 2',
  'Read Scoring rules.pdf · p. 1', 'Calculated 7 * 5 - 2 * 4 + 13',
]

const message = (id: string, userText: string, answer: string, more: Partial<QuickMessage> = {}): QuickMessage =>
  ({ id, userText, previews: [], answer, selected: 0, count: 1, ...more })

export const researchMessage = (id: string, question: string, answer: string, more: Partial<ResearchMessage> = {}): ResearchMessage =>
  ({ id, question, previews: [], attachmentNames: [], answer, steps: [], sources: [], incomplete: false, selected: 0, count: 1, ...more })

const quick: QuickState = {
  revision: 1, messages: [], pendingUserText: '', pendingPreviews: [], streamingAnswer: '', isStreaming: false,
  regeneratingIndex: null, anchorIndex: -1, draft: '', draftRevision: 0, draftImages: [], stoppedPrompt: '', busy: false,
  importing: false, acceptsSteer: false, canSubmit: false, canResearch: true, status: 'Ready', error: null,
  callAppName: 'System audio', captureDisplay: false, captureShortcut: '⌥A', collectShortcut: '⌥⇧A', collecting: false, sendingPages: false, callShortcut: '⌥S', liveCallShortcut: '⌥L', liveCallActive: false, liveCallTimer: '00:00', liveCallHasSpeech: false, providerLabel: 'Codex', modelLabel: 'gpt-6.3-astra',
  effortLabel: 'High', webSearchEnabled: true, availableUpdateVersion: null, audio: null,
}

export const emptyResearch: ResearchState = {
  conversationId: 'empty', version: 1, anchor: -1, anchorIndex: -1, phase: 'ready', subject: '', folderName: '', folderCount: '',
  folders: [], canEditFolders: true, error: null, webSearchEnabled: true,
  effortLabel: 'High', providerLabel: 'Codex', messages: [], draft: '', draftRevision: 0, restoreMode: '', restoredText: '',
  attachments: [], attachmentPreviews: [], stoppedPrompt: '', mic: null,
}

const KESTREL = 'Find the Kestrel score for x = 5 and y = 4 using the revised rule.'
const course: ResearchState = {
  ...emptyResearch, conversationId: 'course', anchor: 0, subject: KESTREL, folderName: 'Statistics', folderCount: '12 files · 184 pages',
  folders: [folderItem('stats')],
}
const answered: ResearchState = {
  ...course, phase: 'done', canEditFolders: false,
  messages: [
    researchMessage('r1', KESTREL, SCORE, { steps: STEPS, sources: SOURCES, count: 2, selected: 1 }),
    researchMessage('r2', 'Can the score ever drop below zero?', FOLLOWUP,
      { previews: [problemPage(2, 'K = 7x − 2y + 13')], attachmentNames: ['Entry sheet.png'], steps: ['Read Scoring rules.pdf · p. 2'], sources: SOURCES.slice(0, 1) }),
  ],
}
const several = [folderItem('stats'), folderItem('algebra'), folderItem('labs')]
const kestrelQuick: QuickState = {
  ...quick, draft: 'Check the units',
  messages: [message('q1', KESTREL, 'I need the revised scoring rule to calculate the result. Can you share the formula?')],
}

const layout: PanelLayoutState = {
  researchOpen: false, researchOnLeft: false, quickInFront: true, activePane: 'quick', researchTransition: 'idle', compactWidth: null,
}
const beside: PanelLayoutState = { ...layout, researchOpen: true, quickInFront: false }

// Each scenario opens on a step. The other steps show up as "States" in the toolbar.
export const PANELS: Record<string, () => PanelState> = {
  split: () => ({
    layout: beside,
    quick: { ...quick, draft: 'What if I shift sine by π/2?', messages: [message('q1', 'Where do sin x and cos x intersect?', INTERSECTIONS)] },
    research: {
      ...emptyResearch, conversationId: 'split', anchor: 0, phase: 'done', subject: 'Where do sin x and cos x intersect?',
      messages: [researchMessage('r1', 'Plot both curves and mark the crossings.', CROSSINGS, { steps: ['Calculated pi / 4 and 5 * pi / 4'] })],
    },
  }),
  empty: () => ({ layout, quick, research: null }),
  denied: () => ({
    layout, quick: { ...quick, error: 'Slipglass can’t see the screen. Allow access in Settings, then try again.' }, research: null,
  }),
  thread: () => ({
    layout,
    quick: {
      ...quick,
      messages: [
        message('q1', '', ROOTS, { previews: [problemPage(4, '2x² − 5x − 3 = 0')], selected: 1, count: 2 }),
        message('q2', 'Why is the second root negative?', NEGATIVE),
      ],
    },
    research: null,
  }),
  draft: () => ({
    layout,
    quick: {
      ...quick, draft: 'Solve both, short answers', canSubmit: true,
      draftImages: [
        { id: 'a', preview: problemPage(7, '∫ x eˣ dx') }, { id: 'b', preview: problemPage(8, 'lim sin x / x') },
        { id: 'c', preview: circuitPage() },
      ],
    },
    research: null,
  }),
  steer: () => ({
    layout,
    quick: { ...quick, pendingUserText: 'Solve both, short answers', pendingPreviews: [problemPage(7, '∫ x eˣ dx'), problemPage(8, 'lim sin x / x')] },
    research: null,
  }),
  stopped: () => ({
    layout,
    quick: {
      ...quick, messages: [message('q1', 'Where do sin x and cos x intersect?', INTERSECTIONS)],
      stoppedPrompt: 'Now sketch both curves on the same axes and label every crossing between 0 and 2π.',
      error: 'The provider did not respond within 90 seconds.',
    },
    research: null,
  }),
  recording: () => ({ layout, quick, research: null }),
  'recording-app': () => ({ layout, quick: { ...quick, callAppName: 'Telegram' }, research: null }),
  dictation: () => ({ layout, quick: { ...quick, messages: [message('q1', 'What current flows here?', CURRENT, { previews: [circuitPage()] })] }, research: null }),
  course: () => ({ layout: beside, quick: kestrelQuick, research: {
    ...course, phase: 'indexing', folderCount: '', folders: [folderItem('stats', 'indexing')], webSearchEnabled: false,
  } }),
  answered: () => ({ layout: beside, quick: kestrelQuick, research: answered }),
  folders: () => ({
    layout: beside, quick: kestrelQuick,
    research: {
      ...answered, folderName: '3 folders', folderCount: totals(several), folders: several,
      messages: answered.messages.map(item => ({ ...item, sources: [...item.sources, { document: 'D4', title: 'Measurement error.md', page: 1, folder: several[2].name }] })),
    },
  }),
  partial: () => {
    const folders = [folderItem('stats'), folderItem('algebra', 'unavailable'), folderItem('notes', 'empty')]
    return { layout: beside, quick: kestrelQuick, research: { ...course, folderName: '3 folders', folderCount: totals(folders), folders } }
  },
  documents: () => ({
    layout: beside, quick: kestrelQuick, research: { ...course, folderName: 'Selected documents', folderCount: '2 files · 14 pages', folders: [] },
  }),
  start: () => ({ layout: beside, quick: kestrelQuick, research: { ...emptyResearch, conversationId: 'start', anchor: 0, subject: KESTREL } }),
  blocked: () => ({
    layout: beside, quick: kestrelQuick,
    research: { ...course, phase: 'blocked', folderCount: 'Folder unavailable', folders: [folderItem('stats', 'unavailable')], webSearchEnabled: false,
      error: 'Reconnect the folder or choose another one in Settings.' },
  }),
}

export const settings: SettingsState = {
  version: 1, appliedSeq: 0, mode: 'settings', onboardingStep: 'permissions', appVersion: '0.7.4', appBuild: '31', activeTab: 'overview',
  draft: {
    api: false, base: 'https://api.openai.com/v1', codexModel: 'gpt-6.3-astra', codexEffort: 'high', webSearch: true,
    apiModel: 'gpt-6.3-astra', source: 'system', display: false, extraCaptureProtection: false, menuIcon: 'always', floatingBar: 'liveCall', liveLanguage: 'auto',
    researchFolders: [folderItem('stats'), folderItem('algebra')],
    instructions: 'Reply in the language of the question. Give a short answer first. Solve all tasks in order and show the necessary ' +
      'calculations for math problems.',
  },
  hasUnsavedChanges: false, hasStoredApiKey: true, codexInstalled: true, providerDisplay: 'Codex', screenAllowed: true,
  screenRequested: false, screenCaptureStatus: 'verified', micStatus: 'allowed',
  updatesConfigured: true, canCheckForUpdates: true, automaticUpdateChecks: true, availableUpdateVersion: null,
  liveModelsReady: true, liveModelsBytes: 76_000_000,
  audioSources: [
    { id: 'system', label: 'All system audio' }, { id: 'ru.keepcoder.Telegram', label: 'Telegram' },
    { id: 'com.microsoft.teams2', label: 'Microsoft Teams' }, { id: 'com.google.Chrome', label: 'Google Chrome' },
    { id: 'us.zoom.xos', label: 'Zoom' }, { id: 'com.hnc.Discord', label: 'Discord' }, { id: 'com.apple.Safari', label: 'Safari' },
  ],
  availableEfforts: ['low', 'medium', 'high', 'xhigh', 'max'], effortsLoading: false, catalogError: null,
  shortcuts: [
    { name: 'askScreen', label: '⌥A', unavailable: false, tested: false, recording: false, alternateLabel: '⌃⌥A', validationError: null },
    { name: 'collectPage', label: '⌥⇧A', unavailable: false, tested: false, recording: false, alternateLabel: '⌃⌥⇧A', validationError: null },
    { name: 'askRegion', label: '⌥R', unavailable: false, tested: false, recording: false, alternateLabel: '⌃⌥R', validationError: null },
    { name: 'askCall', label: '⌥S', unavailable: false, tested: false, recording: false, alternateLabel: '⌃⌥S', validationError: null },
    { name: 'toggleLiveCall', label: '⌥L', unavailable: false, tested: false, recording: false, alternateLabel: '⌃⌥L', validationError: null },
    { name: 'toggleAnswer', label: '⌥Z', unavailable: false, tested: false, recording: false, alternateLabel: '⌃⌥Z', validationError: null },
  ],
  researchIndexStatus: 'ready', researchIndexSummary: 'Ready · 21 files · 396 pages',
  hasUnavailableShortcuts: false, statusMessage: null, statusIsError: false,
}
