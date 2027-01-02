import type {
  CourseFolderItem, PageContent, PanelCommand, PanelState, QuickMessageAction, QuickState, ResearchMessage, ResearchMessageAction, ResearchState,
} from '../bridge/types'
import {
  CROSSINGS, FOLLOWUP, INTERSECTIONS, PANELS, QUICK_REPLIES, LIBRARY, SCORE, SOURCES, STEERED, STEPS, emptyResearch, folderItem, researchMessage, totals,
} from './fixtures'
import { problemPage, scoringScan } from './pages'
import { uid } from './uid'

type Timer = ReturnType<typeof setTimeout>

const wait = (ms: number, run: () => void) => setTimeout(run, ms)
const clock = (seconds: number) => `0:${String(seconds).padStart(2, '0')}`

// Resizes the page for a wide or a compact window and animates the frame around it.
// Answers with both widths, or null when the window stays as it is.
export type Reframe = (wide: boolean) => Promise<{ from: number; to: number } | null>

// The frame takes as long as the page needs to show or hide Research.
export const OPEN = 240
export const CLOSE = 190

// Plays the Swift side: owns the state, answers commands and pushes text in chunks.
export class MockPanel {
  private state: PanelState
  private quickTimer?: Timer
  private researchTimer?: Timer
  private recordTimer?: Timer
  private replies = 0
  // Versions and what followed them, per message id.
  private versions = new Map<string, string[]>()

  // Grows with every open and close, so a late step of an older one does nothing.
  private turn = 0

  constructor(private scenario: string, private notify: (event: string) => void, private reframe: Reframe) {
    this.state = (PANELS[scenario] ?? PANELS.empty)()
  }

  start() {
    this.push()
    switch (this.scenario) {
      case 'steer': this.answerQuick(STEERED, 26); break
      case 'recording':
      case 'recording-app': this.record('call'); break
      case 'dictation': this.record('dictation'); break
      case 'course': this.indexThenAnswer(); break
    }
  }

  private push() {
    const now = this.state.research
    if (now) this.state = { ...this.state, research: { ...now, canEditFolders: !now.messages.length && ['ready', 'blocked'].includes(now.phase) } }
    window.slipglassPanel?.setState(structuredClone(this.state))
    // An anchor belongs to a single push, as in the app.
    const { quick, research } = this.state
    this.state = { ...this.state, quick: { ...quick, anchorIndex: -1 }, research: research && { ...research, anchorIndex: -1 } }
  }
  private quick(patch: Partial<QuickState>) { this.state = { ...this.state, quick: { ...this.state.quick, ...patch } } }
  private research(patch: Partial<ResearchState>) {
    const { research } = this.state
    if (research) this.state = { ...this.state, research: { ...research, ...patch, version: research.version + 1 } }
  }
  private layout(patch: Partial<PanelState['layout']>) { this.state = { ...this.state, layout: { ...this.state.layout, ...patch } } }

  // --- Quick

  private answerQuick(answer: string, pace = 14) {
    clearTimeout(this.quickTimer)
    const { quick } = this.state
    this.quick({
      revision: quick.revision + 1, isStreaming: true, busy: true, acceptsSteer: true, streamingAnswer: '', error: null, stoppedPrompt: '',
      status: 'Thinking…', draftImages: [],
    })
    this.push()
    const begin = () => {
      this.quick({ status: 'Answering…' })
      this.push()
      this.stream(answer, pace, text => {
        this.quick({ streamingAnswer: text })
        window.slipglassPanel?.setStreamText({ target: 'quick', revision: this.state.quick.revision, text })
      }, timer => { this.quickTimer = timer }, () => this.finishQuick(answer))
    }
    this.quickTimer = wait(900, () => {
      if (!this.state.quick.webSearchEnabled || this.replies % 2) return begin()
      this.quick({ status: 'Searching the web…' })
      this.push()
      this.quickTimer = wait(1300, begin)
    })
  }

  private stream(answer: string, pace: number, emit: (text: string) => void, keep: (timer: Timer) => void, done: () => void) {
    let at = 0
    const tick = () => {
      at = Math.min(answer.length, at + 3 + Math.floor(Math.random() * 6))
      emit(answer.slice(0, at))
      keep(wait(at < answer.length ? pace + Math.random() * pace * 2 : 60, at < answer.length ? tick : done))
    }
    tick()
  }

  private finishQuick(answer: string) {
    const { quick } = this.state
    this.quick({
      revision: quick.revision + 1, busy: false, isStreaming: false, acceptsSteer: false, status: 'Ready', streamingAnswer: '',
      pendingUserText: '', pendingPreviews: [],
      messages: [...quick.messages, {
        id: `quick-${quick.messages.length}`, userText: quick.pendingUserText, previews: quick.pendingPreviews, answer, selected: 0, count: 1,
      }],
    })
    this.push()
  }

  private submitQuick(text: string): boolean {
    const { quick } = this.state
    const value = text.trim()
    if (quick.acceptsSteer) {
      if (!value) return false
      this.quick({ pendingUserText: [quick.pendingUserText, value].filter(Boolean).join('\n'), draft: '', draftRevision: quick.draftRevision + 1 })
      this.answerQuick(STEERED)
      return true
    }
    if (quick.busy || (!value && !quick.draftImages.length)) return false
    this.quick({
      pendingUserText: value, pendingPreviews: quick.draftImages.map(image => image.preview), draft: '', draftRevision: quick.draftRevision + 1,
    })
    this.answerQuick(QUICK_REPLIES[this.replies++ % QUICK_REPLIES.length])
    return true
  }

  private stopQuick() {
    clearTimeout(this.quickTimer)
    const { quick } = this.state
    if (quick.regeneratingIndex !== null) {
      this.quick({ regeneratingIndex: null, busy: false, status: 'Ready' })
      return this.push()
    }
    this.quick({
      revision: quick.revision + 1, busy: false, importing: false, isStreaming: false, acceptsSteer: false, status: 'Ready',
      stoppedPrompt: quick.pendingUserText, pendingUserText: '', streamingAnswer: '',
      draftImages: quick.pendingPreviews.map((preview, i) => ({ id: `back-${i}`, preview })), pendingPreviews: [],
    })
    this.push()
  }

  private actQuick(index: number, action: QuickMessageAction): boolean {
    const { quick } = this.state
    const message = quick.messages[index]
    if (!message) return false
    if (action === 'copy' || action === 'copyPrompt') return true
    if (quick.busy) return false
    const replace = (patch: Partial<typeof message>) => {
      this.quick({
        revision: this.state.quick.revision + 1, anchorIndex: index, busy: false, regeneratingIndex: null, status: 'Ready',
        messages: this.state.quick.messages.map((item, i) => i === index ? { ...item, ...patch } : item),
      })
      this.push()
    }
    const known = this.versions.get(message.id) ?? (message.count > 1 ? [INTERSECTIONS, message.answer] : [message.answer])
    switch (action) {
      case 'edit':
        this.quick({
          revision: quick.revision + 1, messages: quick.messages.slice(0, index), draft: message.userText, draftRevision: quick.draftRevision + 1,
          draftImages: message.previews.map((preview, i) => ({ id: `edit-${i}`, preview })),
        })
        this.push()
        break
      case 'retry':
        this.quick({ regeneratingIndex: index, busy: true, status: 'Thinking…' })
        this.push()
        this.quickTimer = wait(1800, () => {
          const next = [...known, QUICK_REPLIES[this.replies++ % QUICK_REPLIES.length]]
          this.versions.set(message.id, next)
          replace({ answer: next.at(-1)!, selected: next.length - 1, count: next.length })
        })
        break
      case 'previous':
      case 'next': {
        const selected = message.selected + (action === 'next' ? 1 : -1)
        if (!known[selected]) return false
        this.versions.set(message.id, known)
        replace({ answer: known[selected], selected })
        break
      }
      case 'research': this.openResearch(index)
    }
    return true
  }

  private record(mode: 'call' | 'dictation') {
    clearTimeout(this.recordTimer)
    const { callAppName } = this.state.quick
    const banner = {
      active: true, mode, phase: 'connecting' as const, recording: false, ready: false,
      timer: mode === 'call' ? `Connecting to ${callAppName}…` : 'Connecting microphone…',
      sourceLabel: mode === 'call' ? callAppName : 'Microphone', providerLabel: 'Codex', hasMenuIndicator: this.scenario !== 'recording',
    }
    this.quick({ busy: true, audio: banner, status: banner.timer })
    this.push()
    let seconds = 0
    const tick = () => {
      this.quick({ audio: { ...banner, phase: 'recording', recording: true, ready: true, timer: clock(seconds++) } })
      this.push()
      this.recordTimer = wait(1000, tick)
    }
    this.recordTimer = wait(700, tick)
  }

  private finishRecording(sendDictation = false) {
    clearTimeout(this.recordTimer)
    const { audio } = this.state.quick
    if (!audio) return
    this.quick({ audio: { ...audio, phase: 'transcribing', recording: false, ready: false, timer: 'Transcribing…' } })
    this.push()
    this.recordTimer = wait(1100, () => {
      const { quick } = this.state
      if (audio.mode === 'dictation') {
        const combined = [quick.draft, 'and what if the voltage doubles?'].filter(Boolean).join(' ')
        if (sendDictation) {
          this.quick({ audio: null, busy: false, draft: '', draftRevision: quick.draftRevision + 1 })
          this.submitQuick(combined)
          return
        }
        this.quick({
          audio: null, busy: false, draft: combined,
          draftRevision: quick.draftRevision + 1,
        })
        return this.push()
      }
      this.quick({ audio: null, messages: [], pendingUserText: 'Where do the sine and cosine curves meet?', pendingPreviews: [] })
      this.answerQuick(INTERSECTIONS)
    })
  }

  private cancelQuick() {
    const { quick } = this.state
    if (quick.audio) {
      clearTimeout(this.recordTimer)
      this.quick({ audio: null, busy: false, status: 'Ready' })
    } else if (quick.busy) return this.stopQuick()
    else return this.notify('Panel hidden. Press ⌥Z to bring it back.')
    this.push()
  }

  // --- Research

  private async openResearch(index?: number) {
    const turn = ++this.turn
    const { quick } = this.state
    const anchor = index ?? quick.messages.length - 1
    const message = quick.messages[anchor]
    const compactWidth = window.innerWidth
    this.layout({
      researchOpen: true, quickInFront: false, activePane: 'research', researchTransition: 'opening', compactWidth,
    })
    this.state = {
      ...this.state,
      research: { ...emptyResearch, conversationId: uid(), anchor, subject: message ? message.userText || 'Captured question · 1 page' : '' },
    }
    this.push()
    const grown = await this.reframe(true)
    if (turn !== this.turn) return
    if (!grown) return this.settleLayout()
    wait(OPEN, () => { if (turn === this.turn) this.settleLayout() })
  }

  private settleLayout() {
    this.layout({ researchTransition: 'idle', compactWidth: null })
    this.push()
  }

  private async closeResearch() {
    if (!this.state.layout.researchOpen || this.state.layout.researchTransition === 'closing') return
    const turn = ++this.turn
    clearTimeout(this.researchTimer)
    clearTimeout(this.recordTimer)
    const close = (from: number, to: number) => {
      this.layout({ quickInFront: true, activePane: 'quick', researchTransition: 'closing', compactWidth: to < from ? to : null })
      this.push()
    }
    // The frame shrinks while Research leaves. The page follows once nothing of it shows.
    const shrunk = await this.reframe(false)
    if (turn !== this.turn) return
    close(shrunk?.from ?? 1, shrunk?.to ?? 1)
    // A little past the animation, so the page is narrow before Quick is alone in it.
    await new Promise<void>(resolve => wait(CLOSE + 40, resolve))
    if (turn !== this.turn) return
    this.layout({ researchOpen: false })
    this.state = { ...this.state, research: null }
    this.settleLayout()
  }

  private setFolders(folders: CourseFolderItem[]) {
    clearTimeout(this.researchTimer)
    const indexing = folders.some(item => item.status === 'indexing')
    this.research({
      folders, phase: indexing ? 'indexing' : 'ready', error: null, webSearchEnabled: !indexing,
      folderName: folders.length > 1 ? `${folders.length} folders` : folders[0]?.name ?? '',
      folderCount: indexing || !folders.length ? '' : totals(folders),
    })
    this.push()
    if (indexing) this.researchTimer = wait(1800, () => this.setFolders(folders.map(item => item.status === 'indexing' ? folderItem(item.id) : item)))
  }

  private indexThenAnswer() {
    this.researchTimer = wait(2200, () => {
      this.setFolders([folderItem('stats')])
      this.researchTimer = wait(900, () => this.sendResearch(this.state.research!.subject))
    })
  }

  private patchLast(patch: Partial<ResearchMessage>) {
    const messages = this.state.research!.messages
    this.research({ messages: messages.map((item, i) => i === messages.length - 1 ? { ...item, ...patch } : item) })
  }

  private sendResearch(text: string, prior?: ResearchMessage): boolean {
    const { research } = this.state
    if (!research || !['ready', 'done'].includes(research.phase)) return false
    const message = researchMessage(prior?.id ?? uid(), prior?.question ?? text.trim(), '', {
      previews: prior?.previews ?? research.attachmentPreviews.map(item => item.preview),
      attachmentNames: prior?.attachmentNames ?? research.attachments, selected: prior ? prior.count : 0, count: prior ? prior.count + 1 : 1,
    })
    this.research({
      phase: 'running', error: null, stoppedPrompt: '', attachments: [], attachmentPreviews: [], messages: [...research.messages, message],
      anchorIndex: prior ? research.messages.length : -1,
      ...(!prior && { draft: '', draftRevision: research.draftRevision + 1 }),
    })
    this.push()
    this.runResearch()
    return true
  }

  private runResearch() {
    clearTimeout(this.researchTimer)
    const research = this.state.research!
    const withFiles = !!research.folderName
    const answer = !withFiles ? CROSSINGS : research.messages.length > 1 ? FOLLOWUP : SCORE
    const steps = withFiles ? STEPS : ['Calculated pi / 4 and 5 * pi / 4']
    let at = 0
    const work = () => {
      if (at < steps.length) {
        const step = steps[at++]
        const seen = SOURCES.filter(source => steps.slice(0, at).some(text => text.endsWith(`p. ${source.page}`)))
        this.patchLast({ steps: steps.slice(0, at), sources: withFiles ? seen : [] })
        this.push()
        this.researchTimer = wait(step.startsWith('Read') ? 900 : 650, work)
        return
      }
      this.stream(answer, 14, text => {
        const messages = this.state.research!.messages
        this.state.research!.messages = messages.map((item, i) => i === messages.length - 1 ? { ...item, answer: text } : item)
        window.slipglassPanel?.setStreamText({ target: 'research', revision: this.state.research!.version, text })
      }, timer => { this.researchTimer = timer }, () => {
        this.research({ phase: 'done' })
        this.push()
      })
    }
    this.researchTimer = wait(700, work)
  }

  private stopResearch() {
    clearTimeout(this.researchTimer)
    const research = this.state.research!
    if (research.phase === 'running') {
      const last = research.messages.at(-1)!
      this.research({
        phase: research.messages.length > 1 ? 'done' : 'ready', messages: research.messages.slice(0, -1), stoppedPrompt: last.question,
        error: null,
      })
    } else if (research.phase === 'indexing') {
      this.research({ phase: 'blocked', folderCount: 'Indexing stopped' })
    } else this.research({ phase: research.messages.length ? 'done' : 'ready' })
    this.push()
  }

  private actResearch(index: number, action: ResearchMessageAction): boolean {
    const research = this.state.research!
    const message = research.messages[index]
    if (!message) return false
    if (action === 'copy' || action === 'copyPrompt') return true
    if (action === 'edit') {
      this.research({
        messages: research.messages.slice(0, index), phase: index ? 'done' : 'ready', draft: message.question,
        draftRevision: research.draftRevision + 1, restoreMode: 'edit', restoredText: message.question,
        attachments: message.attachmentNames,
        attachmentPreviews: message.previews.map(preview => ({ id: uid(), preview })),
      })
      this.push()
    } else if (action === 'retry') {
      this.research({ messages: research.messages.slice(0, index) })
      return this.sendResearch('', message)
    } else {
      const selected = message.selected + (action === 'next' ? 1 : -1)
      const other = message.answer === SCORE ? FOLLOWUP : SCORE
      this.research({
        anchorIndex: index, messages: research.messages.map((item, i) => i === index ? { ...item, selected, answer: other } : item),
      })
      this.push()
    }
    return true
  }

  private dictateResearch() {
    this.research({ mic: { active: true, phase: 'connecting', label: 'Connecting…', ready: false }, error: null })
    this.push()
    let seconds = 0
    const tick = () => {
      this.research({ mic: { active: true, phase: 'recording', label: clock(seconds++), ready: true } })
      this.push()
      this.recordTimer = wait(1000, tick)
    }
    this.recordTimer = wait(600, tick)
  }

  private endMic(text?: string, send = false) {
    clearTimeout(this.recordTimer)
    const research = this.state.research!
    if (text && send) {
      const combined = [research.draft, text].filter(Boolean).join(' ')
      this.research({ mic: null, draft: '', draftRevision: research.draftRevision + 1 })
      this.sendResearch(combined)
      return
    }
    this.research({
      mic: null,
      ...(text && { draft: [research.draft, text].filter(Boolean).join(' '), draftRevision: research.draftRevision + 1, restoreMode: 'append', restoredText: text }),
    })
    this.push()
  }

  private page(key: string): PageContent | null {
    if (key === 'D1:2') return { text: 'Kestrel score. Revised rule. K = 7x − 2y + 13', image: scoringScan() }
    if (key === 'D1:1') return {
      text: 'Kestrel score\n\nFirst edition\n\nScores were read from a table. For x = 5 and y = 4 the table gives 38.\n\n' +
        'This table is kept for reference only. See the revised rule on the next page for any entry scored after the change.', image: '',
    }
    return null
  }

  // --- Commands

  handle = async (command: PanelCommand): Promise<unknown> => {
    // The native bridge always answers on a later turn.
    await new Promise(resolve => setTimeout(resolve, 12))
    const { quick, research } = this.state
    switch (command.type) {
      case 'windowDrag':
      case 'setDragRegions': return true
      case 'setActivePane': this.layout({ activePane: command.pane, quickInFront: command.pane === 'quick' }); this.push(); return true
      case 'focusPane': this.layout({ activePane: command.pane }); this.push(); return true
      case 'openResearch': void this.openResearch(command.index); return true
      case 'closeResearch': void this.closeResearch(); return true
      case 'openSettings': this.notify('Opens the Settings window. See it under Settings in the screen list.'); return true
      case 'hidePanel': this.notify('Panel hidden. Press ⌥Z to bring it back.'); return true
      case 'newChat':
        clearTimeout(this.quickTimer)
        await this.closeResearch()
        this.state = PANELS.empty()
        this.quick({ revision: quick.revision + 1, draftRevision: quick.draftRevision + 1 })
        this.push()
        return true
      case 'quick.setDraft': this.quick({ draft: command.text }); return true
      case 'quick.submit':
        if (command.revision !== quick.revision || command.draftRevision !== quick.draftRevision ||
          command.steering !== quick.acceptsSteer) return false
        return this.submitQuick(command.text)
      case 'quick.stop': this.stopQuick(); return true
      case 'quick.cancel': this.cancelQuick(); return true
      case 'quick.attachFiles':
      case 'quick.paste':
        this.quick({ importing: true, busy: true, status: 'Adding images…' })
        this.push()
        this.quickTimer = wait(700, () => {
          const n = this.state.quick.draftImages.length
          this.quick({
            importing: false, busy: false, status: 'Ready',
            draftImages: [...this.state.quick.draftImages, { id: uid(), preview: problemPage(n + 1, 'y = e¹ᐟ⁽¹⁻ˣ⁾') }],
          })
          this.push()
        })
        return true
      case 'quick.capture': {
        const n = quick.draftImages.length + 1
        this.quick({ draftImages: [...quick.draftImages, { id: uid(), preview: problemPage(n, '2x² − 5x − 3 = 0') }] })
        this.submitQuick(quick.draft.trim() || 'Solve 2x² − 5x − 3 = 0.')
        return true
      }
      case 'quick.recordCall':
        this.record('call')
        return true
      case 'quick.removeDraftImage':
        if (quick.busy || !quick.draftImages.some(page => page.id === command.key)) return false
        this.quick({ draftImages: quick.draftImages.filter(page => page.id !== command.key) })
        this.push()
        return true
      case 'quick.dictate': this.record('dictation'); return true
      case 'quick.stopRecording': this.finishRecording(false); return true
      case 'quick.sendDictation': this.finishRecording(true); return true
      case 'quick.copyStopped': return true
      case 'quick.editStopped':
        this.quick({ draft: quick.stoppedPrompt, draftRevision: quick.draftRevision + 1, stoppedPrompt: '', error: null })
        this.push()
        return true
      case 'quick.messageAction': return command.revision === quick.revision && this.actQuick(command.index, command.action)
    }
    if (!research) return false
    switch (command.type) {
      case 'research.setDraft': this.state = { ...this.state, research: { ...research, draft: command.text } }; return true
      case 'research.send': return this.sendResearch(command.text)
      case 'research.steer': {
        const last = research.messages.at(-1)
        if (research.phase !== 'running' || last?.id !== command.messageId || !command.text.trim()) return false
        this.patchLast({ question: last.question + '\n' + command.text.trim(), answer: '' })
        this.research({ draft: '', draftRevision: research.draftRevision + 1 })
        this.push()
        this.runResearch()
        return true
      }
      case 'research.stop': this.stopResearch(); return true
      case 'research.chooseFolder': {
        const known = research.folders.filter(item => item.status === 'ready')
        const next = LIBRARY.find(({ id }) => !known.some(item => item.id === id))
        if (next) this.setFolders([...known, folderItem(next.id, 'indexing')])
        else this.notify('The demo has no more folders to add.')
        return true
      }
      case 'research.removeFolder':
        this.setFolders(command.id ? research.folders.filter(item => item.id !== command.id) : [])
        return true
      case 'research.attach': {
        const n = research.attachments.length + 1
        this.research({
          attachments: [...research.attachments, `Entry sheet ${n}.png`],
          attachmentPreviews: [...research.attachmentPreviews, { id: uid(), preview: problemPage(n, 'K = 7x − 2y + 13') }],
        })
        this.push()
        return true
      }
      case 'research.detach':
        if (research.mic?.active || ['running', 'importing', 'indexing'].includes(research.phase) ||
          !research.attachmentPreviews.some(page => page.id === command.key)) return false
        this.research({
          attachments: research.attachments.filter((_, i) => research.attachmentPreviews[i]?.id !== command.key),
          attachmentPreviews: research.attachmentPreviews.filter(page => page.id !== command.key),
        })
        this.push()
        return true
      case 'research.micStart': this.dictateResearch(); return true
      case 'research.micFinish': this.endMic('Show the steps.', false); return true
      case 'research.micSend': this.endMic('Show the steps.', true); return true
      case 'research.micCancel': this.endMic(); return true
      case 'research.copyStopped': return true
      case 'research.editStopped':
        this.research({ draft: research.stoppedPrompt, draftRevision: research.draftRevision + 1, stoppedPrompt: '' })
        this.push()
        return true
      case 'research.messageAction': return this.actResearch(command.index, command.action)
      case 'research.openPage':
        await new Promise(resolve => setTimeout(resolve, 160))
        return this.page(command.key)
    }
    return false
  }
}
