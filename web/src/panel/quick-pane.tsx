import { BookOpen, BookOpenCheck, CircleAlert, Globe, Layers, Minus, Radio, RotateCw, SlidersHorizontal, SquarePen } from 'lucide-react'
import { memo, useRef, useState, type ReactNode } from 'react'
import type { QuickMessageAction, QuickState } from '../bridge/types'
import { Answer } from '../components/answer'
import { Composer, DraftImages } from '../components/composer'
import { CopyButton } from '../components/copy-button'
import { DictationBar } from '../components/dictation-bar'
import { Capsule, Dock } from '../components/dock'
import { IconButton } from '../components/icon-button'
import { SlipglassMark } from '../components/slipglass-mark'
import { ErrorNotice } from '../components/notice'
import { PaneBar } from '../components/pane-bar'
import { Prompt } from '../components/prompt'
import { RecordingBar } from '../components/recording-bar'
import { Spinner } from '../components/spinner'
import { StoppedPrompt } from '../components/stopped'
import { Button } from '../components/ui/button'
import { Kbd } from '../components/ui/kbd'
import { Tooltip } from '../components/ui/tooltip'
import { Versions } from '../components/versions'
import { TileArt, Viewfinder, type Aim } from '../components/viewfinder'
import { sendPanel, sendPanelBool } from '../lib/bridge'
import { cn } from '../lib/cn'
import { useDraft } from '../lib/hooks'
import { useThreadScroll } from '../lib/scroll'
import { ModelMenu } from './model-menu'
import { liveTurn, panelStore, streams } from './store'

// The revision travels with the click, so Swift can refuse one aimed at an old thread.
const act = (index: number, action: QuickMessageAction) =>
  sendPanelBool({ type: 'quick.messageAction', revision: panelStore.get()!.state.quick.revision, index, action })

const pushDraft = (text: string) => { void sendPanel({ type: 'quick.setDraft', text }) }

const searching = (status: string) => /^searching/i.test(status)

function LiveStatus({ status }: { status: string }) {
  return <span role="status" className="flex min-w-0 items-center gap-1.5 text-sm text-soft">
    {searching(status)
      ? <Globe size={14} strokeWidth={1.75} className="shrink-0 animate-live text-accent" aria-hidden />
      : <Spinner className="text-accent" />}
    <span className="truncate">{status || 'Thinking…'}</span>
  </span>
}

const shots = (count: number) => count > 1 ? `${count} screenshots` : 'Screenshot'

interface TurnProps {
  index: number
  text: string
  previews: string[]
  answer: string
  live: boolean
  selected: number
  count: number
  locked: boolean
  canResearch: boolean
  // Shown on the turn being answered or regenerated.
  status: string | null
}

const Turn = memo(function Turn(props: TurnProps) {
  const { index, text, previews, answer, live, selected, count, locked, canResearch, status } = props
  return <section data-turn={index} data-testid="turn" className="mt-6 flex-none first:mt-0">
    <Prompt text={text} previews={previews} locked={locked} label={shots(previews.length)}
      onCopy={live ? undefined : () => act(index, 'copyPrompt')} onEdit={() => act(index, 'edit')} />
    <div className={cn((text || previews.length > 0) && 'mt-2')}>
      <Answer text={answer} live={live ? streams.quick : undefined} />
    </div>
    {/* One row for both the live status and the finished controls, so the last chunk moves nothing. */}
    <div className="actions mt-1.5 -ml-2 flex h-[34px] items-center">
      {live ? <span className="ml-2 min-w-0"><LiveStatus status={status!} /></span> : <>
        <CopyButton className="copy" label="Copy answer" onCopy={() => act(index, 'copy')} />
        <IconButton className={cn('retry', status !== null && 'working !opacity-100 text-accent')} icon={RotateCw}
          iconClass={cn('size-[15px]', status !== null && 'animate-spin')} label="Regenerate answer" disabled={locked}
          onClick={() => act(index, 'retry')} />
        <Versions selected={selected} count={count} locked={locked} onMove={step => act(index, step)} />
        {status !== null && <span role="status" className="ml-1.5 min-w-0 truncate text-sm text-soft">{status}</span>}
        <span className="flex-1" />
        {canResearch && <Tooltip label="Check it in Research">
          <Button variant="tint" className="research px-2.5" aria-label="Research this answer" disabled={locked}
            onClick={() => act(index, 'research')}>
            <BookOpenCheck size={15} strokeWidth={1.75} aria-hidden />
            <span className="hidden @min-[332px]:inline">Research</span>
          </Button>
        </Tooltip>}
      </>}
    </div>
  </section>
})

function Center({ children }: { children: ReactNode }) {
  return <div className="m-auto flex w-full max-w-[440px] flex-col items-center px-1 py-2 text-center">{children}</div>
}

const Title = ({ children }: { children: ReactNode }) =>
  <h1 className="text-[20px] leading-[25px] font-[620] tracking-[-0.017em] text-balance">{children}</h1>

function EmptyState({ quick }: { quick: QuickState }) {
  const [aim, setAim] = useState<Aim>('rest')
  const { audio } = quick
  if (audio?.active && audio.mode === 'call') return <Center>
    <Viewfinder aim={audio.recording ? 'audio' : 'rest'} />
    <div className="mt-2.5"><Title>
      {audio.recording ? `Listening to ${audio.sourceLabel === 'System audio' ? 'system audio' : audio.sourceLabel}` : audio.sourceLabel}
    </Title></div>
    <p className="mt-1.5 max-w-[264px] text-pretty text-soft">
      Press Send to transcribe the question and answer it.
    </p>
  </Center>
  if (quick.collecting) return <Center>
    <Layers size={32} strokeWidth={1.5} className="mb-3 text-accent" aria-hidden />
    <Title>Collecting pages</Title>
    <div className="mt-4 grid grid-cols-[auto_auto] items-center gap-x-3 gap-y-2.5 text-left text-soft">
      {quick.collectShortcut && <><Kbd className="shrink-0" keys={quick.collectShortcut} /><span>Add another page</span></>}
      {quick.captureShortcut && !quick.error && <><Kbd keys={quick.captureShortcut} /><span>Send together</span></>}
    </div>
  </Center>
  if (quick.busy && audio?.mode !== 'dictation') return <Center>
    <Spinner size={20} className="text-accent" />
    <p role="status" className="mt-3 text-soft">{quick.status}</p>
  </Center>
  if (quick.error) return <Center>
    <CircleAlert size={26} strokeWidth={1.5} className="text-warn" aria-hidden />
    <p role="alert" data-testid="error" className="mt-3 max-w-[272px] text-lg text-pretty select-text">{quick.error}</p>
    <Button size="lg" className="mt-4" onClick={() => sendPanel({ type: 'openSettings' })}>Open Settings</Button>
  </Center>
  const ways = [
    { aim: 'window', label: quick.captureDisplay ? 'Capture display' : 'Capture window', keys: quick.captureShortcut, command: 'quick.capture' },
    { aim: 'image', label: 'Paste screenshot', keys: '⌘V', command: 'quick.paste' },
    { aim: 'audio', label: 'Record audio', keys: quick.callShortcut, command: 'quick.recordCall' },
  ] as const
  return <Center>
    <Viewfinder aim={aim} className="[@media(max-height:400px)]:hidden" />
    <div className="mt-1 mb-4 @min-[352px]:mt-2.5 @min-[352px]:mb-6"><Title>Ask about what’s on screen</Title></div>
    <ul className="tiles" onPointerLeave={() => setAim('rest')}>
      {ways.map(way => <li key={way.aim} className="tile relative" data-testid={`tile-${way.aim}`}
        onPointerEnter={() => setAim(way.aim)}>
        <button type="button" className="tile-hit" aria-label={way.label} onFocus={() => setAim(way.aim)}
          onBlur={() => setAim('rest')} onClick={() => sendPanel({ type: way.command })} />
        <TileArt kind={way.aim} />
        <span>{way.label}</span>
        {way.keys ? <Kbd keys={way.keys} /> : <Button variant="tint" size="sm" className="relative z-1 -my-0.5"
          aria-label={`Set shortcut: ${way.label}`} onClick={() => sendPanel({ type: 'openSettings' })}>Set shortcut</Button>}
      </li>)}
    </ul>
    <div className="mt-3 flex items-center justify-center">
      <Button variant={quick.liveCallActive ? 'tint' : 'ghost'} size="sm" data-testid="empty-live-call"
        className="gap-1.5 rounded-full px-3 text-sm"
        onClick={() => sendPanel({ type: quick.liveCallActive ? 'quick.answerLiveCall' : 'quick.toggleLiveCall' })}>
        <Radio size={14} strokeWidth={1.8} className={quick.liveCallActive ? 'animate-live text-accent' : 'text-soft'} aria-hidden />
        <span>{quick.liveCallActive ? `Live Call · ${quick.liveCallTimer}` : 'Live Call'}</span>
        {!quick.liveCallActive && quick.liveCallShortcut && <Kbd size="sm" keys={quick.liveCallShortcut} />}
      </Button>
    </div>
  </Center>
}

export const hasQuickContent = (quick: QuickState) =>
  quick.messages.length > 0 || liveTurn(quick) || !!quick.stoppedPrompt || quick.draftImages.length > 0 || !!quick.error

export function QuickHeader({ quick, researchOpen, hasDraft }: { quick: QuickState; researchOpen: boolean; hasDraft: boolean }) {
  const audio = !!quick.audio?.active
  return <PaneBar className="swap">
    <SlipglassMark className="mr-2 shrink-0 text-accent" />
    <h2 className="mr-1 shrink-0 font-[620] tracking-[-0.006em]">Quick</h2>
    <ModelMenu quick={quick} />
    {quick.liveCallActive && <Tooltip label={quick.callShortcut ? `Answer latest live question (${quick.callShortcut})` : 'Answer latest live question'}>
      <Button variant="tint" size="sm" data-testid="live-call-chip"
        className="ml-1.5 h-[26px] shrink-0 gap-1 rounded-full px-2 text-xs font-medium"
        onClick={() => sendPanel({ type: 'quick.answerLiveCall' })}>
        <span className="size-1.5 rounded-full bg-accent animate-live" aria-hidden />
        <span className="tabular-nums">{quick.liveCallTimer}</span>
      </Button>
    </Tooltip>}
    <span className="min-w-1 flex-1" />
    <Tooltip label={researchOpen ? 'Close Research' : 'Check it against your files'}>
      <Button variant="ghost" className="h-[30px] min-w-[30px] rounded-[10px] px-[7px]" aria-label={researchOpen ? 'Close Research' : 'Research'}
        data-research-toggle="" aria-pressed={researchOpen} disabled={audio || quick.importing || quick.collecting}
        onClick={() => sendPanel({ type: researchOpen ? 'closeResearch' : 'openResearch' })}>
        <BookOpen size={16} strokeWidth={1.75} aria-hidden />
        <span className="hidden @min-[382px]:inline">Research</span>
      </Button>
    </Tooltip>
    <IconButton icon={SquarePen} label="New chat" disabled={quick.collecting || quick.busy || !(hasQuickContent(quick) || hasDraft || researchOpen)}
      onClick={() => sendPanel({ type: 'newChat' })} />
    <IconButton icon={SlidersHorizontal}
      label={quick.availableUpdateVersion ? `Settings · Update v${quick.availableUpdateVersion} available` : 'Settings'}
      badge={!!quick.availableUpdateVersion}
      onClick={() => sendPanel({ type: 'openSettings' })} />
    <IconButton icon={Minus} label="Hide Slipglass" onClick={() => sendPanel({ type: 'hidePanel' })} />
  </PaneBar>
}

export function QuickPane({ quick, researchOpen, header }: {
  quick: QuickState
  researchOpen: boolean
  // Off while both panes share one switcher.
  header: boolean
}) {
  const scroll = useThreadScroll('quick')
  const field = useRef<HTMLTextAreaElement>(null)
  const draft = useDraft(quick.draft, quick.draftRevision, pushDraft, field)
  const { audio, messages, busy } = quick
  const live = liveTurn(quick)
  const callAudio = !!audio?.active && audio.mode === 'call'
  const dictationPhase = audio?.active && audio.mode === 'dictation' ? audio.phase : null
  const inlineDictation = dictationPhase === 'recording' || dictationPhase === 'transcribing'
  const filled = !!draft.value.trim()
  // Same rule as Swift, applied to the text on screen rather than its last echo.
  const canSubmit = quick.collecting ? quick.canSubmit : quick.acceptsSteer ? filled : !busy && (filled || quick.draftImages.length > 0)
  const empty = !messages.length && !live

  function submit() {
    if (!canSubmit) return
    void draft.submit(text => sendPanelBool({
      type: 'quick.submit', text, revision: quick.revision, draftRevision: quick.draftRevision, steering: quick.acceptsSteer,
    }))
  }

  const turns = messages.map((message, index) => <Turn key={index} index={index} text={message.userText} previews={message.previews}
    answer={message.answer} live={false} selected={message.selected} count={message.count} locked={busy || quick.collecting}
    canResearch={quick.canResearch} status={quick.regeneratingIndex === index ? quick.status : null} />)
  // Keyed by position: the finished turn takes over the same DOM, graphs included.
  if (live) turns.push(<Turn key={messages.length} index={messages.length} text={quick.pendingUserText} previews={quick.pendingPreviews}
    answer="" live selected={0} count={1} locked canResearch={quick.canResearch} status={quick.status} />)

  const caption = callAudio && !audio!.hasMenuIndicator
    ? 'Hiding the panel discards this recording.'
    : undefined
  const draftAttachments = <DraftImages images={quick.draftImages} disabled={busy}
    onRemove={key => sendPanel({ type: 'quick.removeDraftImage', key })} />

  return <>
    <main ref={scroll} data-testid="quick-thread" className="thread">
      <div className="thread-inner">{empty ? <EmptyState quick={quick} /> : turns}</div>
    </main>
    {header && <QuickHeader quick={quick} researchOpen={researchOpen} hasDraft={!!draft.value} />}
    <Dock>
      {quick.stoppedPrompt && <StoppedPrompt text={quick.stoppedPrompt} locked={busy || quick.collecting}
        separateEdit={filled || quick.draftImages.length > 0}
        onCopy={() => sendPanelBool({ type: 'quick.copyStopped' })}
        onEdit={() => sendPanel({ type: 'quick.editStopped' })}
        onSubmitSeparate={edited => sendPanelBool({ type: 'quick.resendStopped', text: edited })} />}
      {quick.error && quick.collecting && <ErrorNotice>
        {quick.error}{quick.canSubmit ? ' Retry or click Send to use the pages shown.' : ' Retry or cancel.'}
      </ErrorNotice>}
      {quick.error && !empty && !quick.collecting && <ErrorNotice action={<Button variant="ghost" size="sm" className="-my-0.5 text-warn"
        onClick={() => sendPanel({ type: 'openSettings' })}>Settings</Button>}>{quick.error}</ErrorNotice>}
      <Capsule>
        {quick.collecting && <div data-testid="collection" className="flex h-9 items-center gap-2 px-3 pt-1 text-sm">
          {busy ? <Spinner className="text-accent" /> : <Layers size={15} className="text-accent" aria-hidden />}
          <span role="status" className="min-w-0 truncate font-medium">{busy
            ? quick.sendingPages ? 'Preparing to send…' : 'Capturing…'
            : quick.draftImages.length === 1 ? '1 page' : `${quick.draftImages.length} pages`}</span>
          {!empty && !busy && !quick.error && quick.captureShortcut && <span className="inline-flex items-center gap-1 text-soft">Send <Kbd size="sm" keys={quick.captureShortcut} /></span>}
          <span className="flex-1" />
          <Button variant="ghost" size="sm" onClick={() => sendPanel({ type: 'quick.cancel' })}>Cancel</Button>
        </div>}
        {callAudio && <RecordingBar recording={audio!.recording} timer={audio!.timer} source={audio!.sourceLabel}
          action="Send" ready={audio!.ready} caption={caption}
          onCancel={() => sendPanel({ type: 'quick.cancel' })} onFinish={() => sendPanel({ type: 'quick.stopRecording' })} />}
        {inlineDictation && <DictationBar pane="quick" phase={dictationPhase} provider={audio!.providerLabel} canSend={dictationPhase === 'recording'}
          onCancel={() => sendPanel({ type: 'quick.cancel' })}
          onStop={() => sendPanel({ type: 'quick.stopRecording' })}
          onSend={() => sendPanel({ type: 'quick.sendDictation' })}
          attachments={draftAttachments} />}
        <Composer field={field} label="Message" value={draft.value} onChange={draft.change} onSubmit={submit} hidden={callAudio || inlineDictation}
          placeholder={quick.collecting ? 'Add a question…' : quick.acceptsSteer ? 'Refine this answer…' : empty ? 'Ask a question…' : 'Ask a follow-up…'}
          canSubmit={canSubmit} steering={quick.acceptsSteer} sendLabel="Send" busy={busy && !quick.collecting && !dictationPhase} importing={quick.importing}
          onStop={() => sendPanel({ type: 'quick.stop' })} onDictate={() => sendPanel({ type: 'quick.dictate' })}
          dictateConnecting={dictationPhase === 'connecting'} onCancelDictate={() => sendPanel({ type: 'quick.cancel' })}
          attachLabel="Attach images" attachDisabled={busy || quick.collecting} dictateDisabled={quick.collecting} onAttach={() => sendPanel({ type: 'quick.attachFiles' })}
          attachments={draftAttachments} />
      </Capsule>
    </Dock>
  </>
}
