import { AudioLines, BookOpen, CircleAlert, Globe, Minus, RotateCw, Scan, SlidersHorizontal, SquarePen } from 'lucide-react'
import { memo, useRef, type ReactNode } from 'react'
import type { QuickMessageAction, QuickState } from '../bridge/types'
import { Answer } from '../components/answer'
import { Composer, RemoveButton } from '../components/composer'
import { CopyButton } from '../components/copy-button'
import { IconButton } from '../components/icon-button'
import { LumaMark } from '../components/luma-mark'
import { ErrorNotice } from '../components/notice'
import { PaneHeader } from '../components/pane-header'
import { Prompt } from '../components/prompt'
import { RecordingBar } from '../components/recording-bar'
import { Spinner } from '../components/spinner'
import { StoppedPrompt } from '../components/stopped'
import { Button } from '../components/ui/button'
import { Kbd } from '../components/ui/kbd'
import { Separator } from '../components/ui/separator'
import { Tooltip } from '../components/ui/tooltip'
import { Versions } from '../components/versions'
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

const Turn = memo(function Turn({ index, text, previews, answer, live, selected, count, locked, canResearch, status }: TurnProps) {
  return <section data-turn={index} data-testid="turn" className="mt-4 first:mt-3">
    <Prompt text={text} previews={previews} locked={locked}
      onCopy={live ? undefined : () => act(index, 'copyPrompt')} onEdit={() => act(index, 'edit')} />
    <div className={cn((text || previews.length > 0) && 'mt-3')}>
      <Answer text={answer} live={live ? streams.quick : undefined} />
    </div>
    {/* One row for both the live status and the finished controls, so the last chunk moves nothing. */}
    <div className="actions mt-1 -ml-1.5 flex h-7 items-center">
      {live ? <span className="ml-1.5"><LiveStatus status={status!} /></span> : <>
        <CopyButton className="copy" label="Copy answer" onCopy={() => act(index, 'copy')} />
        <IconButton className={cn('retry', status !== null && 'working !opacity-100 text-accent')} icon={RotateCw}
          iconClass={cn('size-[15px]', status !== null && 'animate-spin')} label="Regenerate answer" disabled={locked}
          onClick={() => act(index, 'retry')} />
        {canResearch && <IconButton className="research" icon={BookOpen} label="Research this answer" disabled={locked}
          onClick={() => act(index, 'research')} />}
        <Versions selected={selected} count={count} locked={locked} onMove={step => act(index, step)} />
        {status !== null && <span role="status" className="ml-1.5 truncate text-sm text-soft">{status}</span>}
      </>}
    </div>
  </section>
})

function Center({ children }: { children: ReactNode }) {
  return <div className="m-auto flex w-full max-w-[272px] flex-col items-center px-1 py-4 text-center">{children}</div>
}

function EmptyState({ quick }: { quick: QuickState }) {
  const { audio } = quick
  if (audio?.active) return <Center>
    <AudioLines size={26} strokeWidth={1.5} className={audio.recording ? 'text-live' : 'text-faint'} aria-hidden />
    <h1 className="mt-3 text-xl font-semibold tracking-[-0.015em]">
      {audio.mode === 'dictation' ? 'Dictation' : audio.recording ? `Recording ${audio.sourceLabel}` : audio.sourceLabel}
    </h1>
    {audio.mode === 'call' && <p className="mt-1 text-pretty text-soft">
      Press Send to transcribe the question and answer it.
    </p>}
  </Center>
  if (quick.busy) return <Center>
    <Spinner size={18} className="text-accent" />
    <p role="status" className="mt-3 text-soft">{quick.status}</p>
  </Center>
  if (quick.error) return <Center>
    <CircleAlert size={24} strokeWidth={1.5} className="text-warn" aria-hidden />
    <p role="alert" data-testid="error" className="mt-3 text-pretty select-text">{quick.error}</p>
    <Button className="mt-3" onClick={() => sendPanel({ type: 'openSettings' })}>Open Settings</Button>
  </Center>
  const ways = [
    { label: 'Capture a window', keys: quick.captureShortcut },
    { label: 'Paste a screenshot', keys: '⌘V' },
    { label: 'Record call audio', keys: quick.callShortcut },
  ]
  return <Center>
    <Scan size={26} strokeWidth={1.5} className="text-accent [@media(max-height:330px)]:hidden" aria-hidden />
    <h1 className="mt-2.5 text-xl font-semibold tracking-[-0.015em]">Ask about an image</h1>
    <dl className="mt-3 w-full max-w-[232px]">
      {ways.map(({ label, keys }) => <div key={label} className="flex h-8 items-center justify-between border-t border-line first:border-0">
        <dt className="text-soft">{label}</dt>
        <dd>{keys ? <Kbd keys={keys} /> : <Button variant="link" size="bare" className="text-sm"
          onClick={() => sendPanel({ type: 'openSettings' })}>Set shortcut</Button>}</dd>
      </div>)}
    </dl>
  </Center>
}

function VoiceConsent({ app }: { app: string }) {
  return <div className="flex min-h-0 flex-1 overflow-y-auto px-4" data-testid="voice-consent">
    <Center>
      <AudioLines size={28} strokeWidth={1.5} className="text-accent" aria-hidden />
      <h1 className="mt-3 text-xl font-semibold tracking-[-0.015em] text-balance">Record audio from {app}?</h1>
      <p className="mt-1.5 text-pretty text-soft">Make sure everyone on the call agrees. Nothing is sent until you press Send.</p>
      <div className="mt-4 flex gap-2">
        <Button size="lg" onClick={() => sendPanel({ type: 'quick.cancel' })}>Cancel</Button>
        <Button size="lg" variant="primary" onClick={() => sendPanel({ type: 'quick.approveVoice' })}>Start Recording</Button>
      </div>
    </Center>
  </div>
}

export const hasQuickContent = (quick: QuickState) =>
  quick.messages.length > 0 || liveTurn(quick) || !!quick.stoppedPrompt || quick.draftImages.length > 0 || !!quick.error

export function QuickHeader({ quick, researchOpen, hasDraft }: { quick: QuickState; researchOpen: boolean; hasDraft: boolean }) {
  const audio = !!quick.audio?.active
  return <PaneHeader>
    <LumaMark className="mr-1.5 shrink-0 text-accent" />
    <h2 className="mr-1 shrink-0 text-base font-semibold tracking-[-0.01em]">Quick</h2>
    <ModelMenu quick={quick} />
    <span className="min-w-1 flex-1" />
    <Tooltip label={researchOpen ? 'Close Research' : 'Check it against your files'}>
      <Button variant="ghost" className="min-w-7 px-1.5 font-normal" aria-label={researchOpen ? 'Close Research' : 'Research'}
        aria-pressed={researchOpen} disabled={audio || quick.importing}
        onClick={() => sendPanel({ type: researchOpen ? 'closeResearch' : 'openResearch' })}>
        <BookOpen size={16} strokeWidth={1.75} aria-hidden />
        {!researchOpen && <span className="hidden @min-[400px]:inline">Research</span>}
      </Button>
    </Tooltip>
    <IconButton icon={SquarePen} label="New chat" disabled={quick.busy || !(hasQuickContent(quick) || hasDraft || researchOpen)}
      onClick={() => sendPanel({ type: 'newChat' })} />
    <IconButton icon={SlidersHorizontal} label="Settings" onClick={() => sendPanel({ type: 'openSettings' })} />
    <Separator orientation="vertical" className="mx-1" />
    <IconButton icon={Minus} label="Hide LumaKey" onClick={() => sendPanel({ type: 'hidePanel' })} />
  </PaneHeader>
}

export function QuickPane({ quick, researchOpen, split }: { quick: QuickState; researchOpen: boolean; split: boolean }) {
  const scroll = useThreadScroll('quick')
  const field = useRef<HTMLTextAreaElement>(null)
  const draft = useDraft(quick.draft, quick.draftRevision, pushDraft, field)
  const { audio, messages, busy } = quick
  const live = liveTurn(quick)
  const recording = !!audio?.active
  const locked = busy || quick.confirmingVoice
  const filled = !!draft.value.trim()
  // Same rule as Swift, applied to the text on screen rather than its last echo.
  const canSubmit = quick.acceptsSteer ? filled : !locked && (filled || quick.draftImages.length > 0)
  const empty = !messages.length && !live

  async function submit() {
    if (!canSubmit) return
    draft.submitted(draft.value)
    await sendPanel({ type: 'quick.submit', text: draft.value })
  }

  const turns = messages.map((message, index) => <Turn key={index} index={index} text={message.userText} previews={message.previews}
    answer={message.answer} live={false} selected={message.selected} count={message.count} locked={locked}
    canResearch={quick.canResearch} status={quick.regeneratingIndex === index ? quick.status : null} />)
  // Keyed by position: the finished turn takes over the same DOM, graphs included.
  if (live) turns.push(<Turn key={messages.length} index={messages.length} text={quick.pendingUserText} previews={quick.pendingPreviews}
    answer="" live selected={0} count={1} locked canResearch={quick.canResearch} status={quick.status} />)

  const caption = !audio ? undefined
    : audio.mode === 'dictation'
      ? audio.recording ? `Transcribe sends audio to ${audio.providerLabel} and adds the text to your draft.` : undefined
      : !audio.hasMenuIndicator ? 'Hiding the panel discards this recording.' : undefined

  return <>
    {(split || !researchOpen) && <QuickHeader quick={quick} researchOpen={researchOpen} hasDraft={!!draft.value} />}
    {quick.confirmingVoice && <VoiceConsent app={quick.callAppName} />}
    <main ref={scroll} data-testid="quick-thread" hidden={quick.confirmingVoice}
      className="scroll-lane flex min-h-0 flex-1 flex-col pr-[9px] pl-[18px]">
      {empty ? <EmptyState quick={quick} /> : <>{turns}<div className="h-3 shrink-0" /></>}
    </main>
    <div hidden={quick.confirmingVoice} className="flex shrink-0 flex-col pt-2">
      {quick.stoppedPrompt && <StoppedPrompt text={quick.stoppedPrompt} locked={locked}
        onCopy={() => sendPanelBool({ type: 'quick.copyStopped' })} onEdit={() => sendPanel({ type: 'quick.editStopped' })} />}
      {quick.error && !empty && <ErrorNotice action={<Button variant="ghost" size="sm" className="-my-1 text-warn"
        onClick={() => sendPanel({ type: 'openSettings' })}>Settings</Button>}>{quick.error}</ErrorNotice>}
      {recording && <RecordingBar recording={audio!.recording} timer={audio!.timer} source={audio!.sourceLabel}
        action={audio!.mode === 'dictation' ? 'Transcribe' : 'Send'} ready={audio!.ready} caption={caption}
        onCancel={() => sendPanel({ type: 'quick.cancel' })} onFinish={() => sendPanel({ type: 'quick.stopRecording' })} />}
      <Composer field={field} label="Message" value={draft.value} onChange={draft.change} onSubmit={submit} hidden={recording}
        placeholder={quick.acceptsSteer ? 'Refine this answer…' : empty ? 'Ask a question…' : 'Ask a follow-up…'}
        canSubmit={canSubmit} steering={quick.acceptsSteer} sendLabel="Send" busy={busy} importing={quick.importing}
        onStop={() => sendPanel({ type: 'quick.stop' })} onDictate={() => sendPanel({ type: 'quick.dictate' })}
        attachLabel="Attach images" attachDisabled={busy} onAttach={() => sendPanel({ type: 'quick.attachFiles' })}
        attachments={quick.draftImages.length > 0 && <div data-testid="draft-images"
          className="mb-1 flex gap-2 overflow-x-auto px-1 pt-1.5 pb-1 [scrollbar-width:none]">
          {quick.draftImages.map((image, index) => <div key={image.id} className="group/thumb relative shrink-0">
            <img src={'data:image/jpeg;base64,' + image.preview} alt={`Page ${index + 1}`} draggable={false}
              className="h-12 w-[72px] rounded-[7px] border border-line bg-fill object-cover object-top" />
            <RemoveButton label={`Remove page ${index + 1}`} disabled={busy}
              className="absolute -top-1.5 -right-1.5 bg-ink text-surface shadow-control"
              onClick={() => sendPanel({ type: 'quick.removeDraftImage', index })} />
          </div>)}
        </div>} />
    </div>
  </>
}
