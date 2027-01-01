import { BookOpen, BookOpenCheck, CircleAlert, Globe, Minus, RotateCw, SlidersHorizontal, SquarePen } from 'lucide-react'
import { memo, useCallback, useMemo, useRef, useState, type ReactNode } from 'react'
import { flushSync } from 'react-dom'
import type { QuickMessageAction, QuickState } from '../bridge/types'
import { Answer } from '../components/answer'
import { Composer, RemoveButton } from '../components/composer'
import { CopyButton } from '../components/copy-button'
import { Capsule, Dock } from '../components/dock'
import { IconButton } from '../components/icon-button'
import { LumaMark } from '../components/luma-mark'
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
import { summarize } from '../lib/markdown'
import { holdingTurn, useThreadScroll } from '../lib/scroll'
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

// A resting turn: what was asked and what came out of it, on two short lines.
function Rest({ text, previews, answer, onOpen }: { text: string; previews: string[]; answer: string; onOpen: () => void }) {
  const line = useMemo(() => summarize(answer), [answer])
  return <button type="button" className="rest flex min-h-[54px] w-full items-center gap-3 py-2 text-left" aria-expanded={false} onClick={onOpen}>
    {previews.length > 0 && <span className="relative shrink-0">
      <img alt="" draggable={false} src={'data:image/jpeg;base64,' + previews[0]}
        className="h-9 w-[54px] rounded-[7px] bg-fill object-cover object-top shadow-[0_0_0_0.5px_var(--color-edge),0_1px_3px_#0a101a24]" />
      {previews.length > 1 && <span className={'absolute -right-1 -bottom-1 min-w-4 rounded-full bg-ink px-1 text-center text-[10.5px] ' +
        'leading-4 font-semibold text-sheet tabular-nums'} aria-hidden>{previews.length}</span>}
    </span>}
    <span className="min-w-0 flex-1">
      <span className="block truncate text-soft">{text || (previews.length ? shots(previews.length) : 'Question')}</span>
      <span className="block h-[22px] truncate text-lg leading-[22px]">
        {line.map((part, i) => 'text' in part ? part.text : <span key={i} dangerouslySetInnerHTML={{ __html: part.math }} />)}
      </span>
    </span>
  </button>
}

interface TurnProps {
  index: number
  text: string
  previews: string[]
  answer: string
  live: boolean
  open: boolean
  selected: number
  count: number
  locked: boolean
  canResearch: boolean
  // Shown on the turn being answered or regenerated.
  status: string | null
  onOpen: (index: number) => void
}

const Turn = memo(function Turn(props: TurnProps) {
  const { index, text, previews, answer, live, open, selected, count, locked, canResearch, status, onOpen } = props
  const card = useRef<HTMLElement>(null)
  return <section ref={card} data-turn={index} data-testid="turn" data-open={open || undefined} tabIndex={-1} className="card">
    <div className="fold" data-open={!open || undefined} inert={open}><div>
      {!live && <Rest text={text} previews={previews} answer={answer} onOpen={() => {
        // The row goes away. A keyboard user continues from the card itself.
        if (card.current!.contains(document.activeElement)) card.current!.focus({ preventScroll: true })
        onOpen(index)
      }} />}
    </div></div>
    {/* Folded turns stay mounted: graphs keep their zoom and images their decoded pixels. */}
    <div className="fold" data-open={open || undefined} inert={!open}><div>
      <div className="pt-2.5 pb-1.5">
        <Prompt text={text} previews={previews} locked={locked} label={shots(previews.length)}
          onCopy={live ? undefined : () => act(index, 'copyPrompt')} onEdit={() => act(index, 'edit')} />
        <div className={cn((text || previews.length > 0) && 'mt-3')}>
          <Answer text={answer} live={live ? streams.quick : undefined} />
        </div>
        {/* One row for both the live status and the finished controls, so the last chunk moves nothing. */}
        <div className="actions mt-1 -mr-1.5 -ml-2 flex h-[34px] items-center">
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
                <span className="hidden @min-[360px]:inline">Research</span>
              </Button>
            </Tooltip>}
          </>}
        </div>
      </div>
    </div></div>
  </section>
})

// The newest turn is open and older ones rest. Picking one puts the others away,
// except an answer that is still arriving.
function useOpenTurns(quick: QuickState, total: number, live: boolean) {
  const { revision, regeneratingIndex: regenerating, anchorIndex: anchor } = quick
  const [view, setView] = useState({ revision, total, regenerating, open: [total - 1] })
  if (view.revision !== revision || view.total !== total || view.regenerating !== regenerating) {
    // An anchor names the turn whose version the reader just switched.
    let open = view.revision !== revision && anchor >= 0 ? [anchor] : view.total !== total ? [total - 1] : view.open
    if (regenerating !== null && !open.includes(regenerating)) open = [...open, regenerating]
    setView({ revision, total, regenerating, open })
  }
  const kept = live ? total - 1 : regenerating
  const pick = useCallback((index: number) => holdingTurn('quick', index, () => flushSync(() =>
    setView(now => ({ ...now, open: kept === null ? [index] : [index, kept] })))), [kept])
  return [view.open, pick] as const
}

function Center({ children }: { children: ReactNode }) {
  return <div className="m-auto flex w-full max-w-[440px] flex-col items-center px-1 py-2 text-center">{children}</div>
}

const Title = ({ children }: { children: ReactNode }) =>
  <h1 className="text-[20px] leading-[25px] font-[620] tracking-[-0.017em] text-balance">{children}</h1>

function EmptyState({ quick }: { quick: QuickState }) {
  const [aim, setAim] = useState<Aim>('rest')
  const { audio } = quick
  if (audio?.active) return <Center>
    <Viewfinder aim={audio.recording ? 'audio' : 'rest'} />
    <div className="mt-2.5"><Title>
      {audio.mode === 'dictation' ? 'Dictate your question' : audio.recording ? `Listening to ${audio.sourceLabel}` : audio.sourceLabel}
    </Title></div>
    {audio.mode === 'call' && <p className="mt-1.5 max-w-[264px] text-pretty text-soft">
      Press Send to transcribe the question and answer it.
    </p>}
  </Center>
  if (quick.busy) return <Center>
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
    { aim: 'audio', label: 'Record call', keys: quick.callShortcut, command: 'quick.recordCall' },
  ] as const
  return <Center>
    <Viewfinder aim={aim} className="[@media(max-height:400px)]:hidden" />
    <div className="mt-1 mb-4 @min-[380px]:mt-2.5 @min-[380px]:mb-6"><Title>Ask about what’s on screen</Title></div>
    <ul className="tiles" onPointerLeave={() => setAim('rest')}>
      {ways.map(way => <li key={way.aim} className="tile press relative" data-testid={`tile-${way.aim}`}
        onPointerEnter={() => setAim(way.aim)}>
        <button type="button" className="tile-hit" aria-label={way.label} onFocus={() => setAim(way.aim)}
          onBlur={() => setAim('rest')} onClick={() => sendPanel({ type: way.command })} />
        <TileArt kind={way.aim} />
        <span>{way.label}</span>
        {way.keys ? <Kbd keys={way.keys} /> : <Button variant="tint" size="sm" className="relative z-1 -my-0.5"
          aria-label={`Set shortcut: ${way.label}`} onClick={() => sendPanel({ type: 'openSettings' })}>Set shortcut</Button>}
      </li>)}
    </ul>
  </Center>
}

export const hasQuickContent = (quick: QuickState) =>
  quick.messages.length > 0 || liveTurn(quick) || !!quick.stoppedPrompt || quick.draftImages.length > 0 || !!quick.error

export function QuickHeader({ quick, researchOpen, hasDraft }: { quick: QuickState; researchOpen: boolean; hasDraft: boolean }) {
  const audio = !!quick.audio?.active
  return <PaneBar>
    <LumaMark className="mr-2 shrink-0 text-accent" />
    <h2 className="mr-1 shrink-0 font-[620] tracking-[-0.006em]">Quick</h2>
    <ModelMenu quick={quick} />
    <span className="min-w-1 flex-1" />
    <Tooltip label={researchOpen ? 'Close Research' : 'Check it against your files'}>
      <Button variant="ghost" className="h-[30px] min-w-[30px] rounded-[10px] px-[7px]" aria-label={researchOpen ? 'Close Research' : 'Research'}
        aria-pressed={researchOpen} disabled={audio || quick.importing}
        onClick={() => sendPanel({ type: researchOpen ? 'closeResearch' : 'openResearch' })}>
        <BookOpen size={16} strokeWidth={1.75} aria-hidden />
        {!researchOpen && <span className="hidden @min-[400px]:inline">Research</span>}
      </Button>
    </Tooltip>
    <IconButton icon={SquarePen} label="New chat" disabled={quick.busy || !(hasQuickContent(quick) || hasDraft || researchOpen)}
      onClick={() => sendPanel({ type: 'newChat' })} />
    <IconButton icon={SlidersHorizontal} label="Settings" onClick={() => sendPanel({ type: 'openSettings' })} />
    <IconButton icon={Minus} label="Hide LumaKey" onClick={() => sendPanel({ type: 'hidePanel' })} />
  </PaneBar>
}

export function QuickPane({ quick, researchOpen, split }: { quick: QuickState; researchOpen: boolean; split: boolean }) {
  const scroll = useThreadScroll('quick')
  const field = useRef<HTMLTextAreaElement>(null)
  const draft = useDraft(quick.draft, quick.draftRevision, pushDraft, field)
  const { audio, messages, busy } = quick
  const live = liveTurn(quick)
  const recording = !!audio?.active
    const filled = !!draft.value.trim()
  // Same rule as Swift, applied to the text on screen rather than its last echo.
  const canSubmit = quick.acceptsSteer ? filled : !busy && (filled || quick.draftImages.length > 0)
  const empty = !messages.length && !live

  async function submit() {
    if (!canSubmit) return
    draft.submitted(draft.value)
    await sendPanel({ type: 'quick.submit', text: draft.value })
  }

  const [open, pick] = useOpenTurns(quick, messages.length + Number(live), live)
  const turns = messages.map((message, index) => <Turn key={index} index={index} text={message.userText} previews={message.previews}
    answer={message.answer} live={false} open={open.includes(index)} selected={message.selected} count={message.count} locked={busy}
    canResearch={quick.canResearch} status={quick.regeneratingIndex === index ? quick.status : null} onOpen={pick} />)
  // Keyed by position: the finished turn takes over the same DOM, graphs included.
  if (live) turns.push(<Turn key={messages.length} index={messages.length} text={quick.pendingUserText} previews={quick.pendingPreviews}
    answer="" live open selected={0} count={1} locked canResearch={quick.canResearch} status={quick.status} onOpen={pick} />)

  const caption = !audio ? undefined
    : audio.mode === 'dictation'
      ? audio.recording ? `Transcribe sends audio to ${audio.providerLabel} and adds the text to your draft.` : undefined
      : !audio.hasMenuIndicator ? 'Hiding the panel discards this recording.' : undefined

  return <>
    <main ref={scroll} data-testid="quick-thread" className="thread">
      <div className="thread-inner">{empty ? <EmptyState quick={quick} /> : turns}</div>
    </main>
    {(split || !researchOpen) && <QuickHeader quick={quick} researchOpen={researchOpen} hasDraft={!!draft.value} />}
    <Dock>
      {quick.stoppedPrompt && <StoppedPrompt text={quick.stoppedPrompt} locked={busy}
        onCopy={() => sendPanelBool({ type: 'quick.copyStopped' })} onEdit={() => sendPanel({ type: 'quick.editStopped' })} />}
      {quick.error && !empty && <ErrorNotice action={<Button variant="ghost" size="sm" className="-my-0.5 text-warn"
        onClick={() => sendPanel({ type: 'openSettings' })}>Settings</Button>}>{quick.error}</ErrorNotice>}
      <Capsule>
        {recording && <RecordingBar recording={audio!.recording} timer={audio!.timer} source={audio!.sourceLabel}
          action={audio!.mode === 'dictation' ? 'Transcribe' : 'Send'} ready={audio!.ready} caption={caption}
          onCancel={() => sendPanel({ type: 'quick.cancel' })} onFinish={() => sendPanel({ type: 'quick.stopRecording' })} />}
        <Composer field={field} label="Message" value={draft.value} onChange={draft.change} onSubmit={submit} hidden={recording}
          placeholder={quick.acceptsSteer ? 'Refine this answer…' : empty ? 'Ask a question…' : 'Ask a follow-up…'}
          canSubmit={canSubmit} steering={quick.acceptsSteer} sendLabel="Send" busy={busy} importing={quick.importing}
          onStop={() => sendPanel({ type: 'quick.stop' })} onDictate={() => sendPanel({ type: 'quick.dictate' })}
          attachLabel="Attach images" attachDisabled={busy} onAttach={() => sendPanel({ type: 'quick.attachFiles' })}
          attachments={quick.draftImages.length > 0 && <div data-testid="draft-images"
            className="flex gap-2.5 overflow-x-auto px-1.5 pt-2 pb-1.5 [scrollbar-width:none]">
            {quick.draftImages.map((image, index) => <div key={image.id} className="relative shrink-0">
              <img src={'data:image/jpeg;base64,' + image.preview} alt={`Page ${index + 1}`} draggable={false}
                className="h-12 w-[72px] rounded-[8px] bg-fill object-cover object-top shadow-[0_0_0_0.5px_var(--color-edge)]" />
              <RemoveButton label={`Remove page ${index + 1}`} disabled={busy}
                className="absolute -top-1.5 -right-1.5 bg-ink text-sheet active:bg-soft"
                onClick={() => sendPanel({ type: 'quick.removeDraftImage', index })} />
            </div>)}
          </div>} />
      </Capsule>
    </Dock>
  </>
}
