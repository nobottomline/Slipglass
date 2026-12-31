import {
  BookOpen, Check, ChevronRight, CircleAlert, Folder, FolderPlus, Globe, GlobeOff, Image, MessageSquareText, RotateCw, X,
} from 'lucide-react'
import { memo, useMemo, useRef, useState, type RefObject } from 'react'
import type { ResearchMessage, ResearchMessageAction, ResearchState } from '../bridge/types'
import { Answer } from '../components/answer'
import { Composer, RemoveButton } from '../components/composer'
import { CopyButton } from '../components/copy-button'
import { IconButton } from '../components/icon-button'
import { ErrorNotice } from '../components/notice'
import { PaneHeader } from '../components/pane-header'
import { Prompt } from '../components/prompt'
import { RecordingBar } from '../components/recording-bar'
import { Spinner } from '../components/spinner'
import { StoppedPrompt } from '../components/stopped'
import { Button } from '../components/ui/button'
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from '../components/ui/collapsible'
import { Versions } from '../components/versions'
import { sendPanel, sendPanelBool } from '../lib/bridge'
import { sourceKey } from '../lib/citations'
import { cn } from '../lib/cn'
import { useDraft } from '../lib/hooks'
import { useThreadScroll } from '../lib/scroll'
import { PageViewer, type Selection } from './page-viewer'
import { streams } from './store'

const act = (index: number, action: ResearchMessageAction) => sendPanelBool({ type: 'research.messageAction', index, action })
const pushDraft = (text: string) => { void sendPanel({ type: 'research.setDraft', text }) }

export const researchBusy = ({ phase }: ResearchState) =>
  phase === 'running' || phase === 'indexing' || phase === 'importing'

function Work({ steps, running }: { steps: string[]; running: boolean }) {
  const [open, setOpen] = useState(false)
  if (!steps.length && !running) return null
  const label = running ? steps.at(-1) || 'Thinking…' : `${steps.length} ${steps.length === 1 ? 'step' : 'steps'}`
  return <Collapsible open={open} onOpenChange={setOpen} className="mb-2">
    <CollapsibleTrigger asChild>
      <Button variant="ghost" size="sm" disabled={!steps.length}
        className="work -ml-1.5 max-w-full gap-1.5 px-1.5 font-normal disabled:opacity-100">
        {running ? <Spinner className="text-accent" /> : <Check size={14} strokeWidth={1.75} className="text-accent" aria-hidden />}
        <span className="truncate" role={running ? 'status' : undefined}>{label}</span>
        <ChevronRight size={13} strokeWidth={1.75} aria-hidden
          className={cn('text-faint transition-[rotate] duration-150 ease-snap', open && 'rotate-90', !steps.length && 'invisible')} />
      </Button>
    </CollapsibleTrigger>
    <CollapsibleContent className="motion-safe:animate-fade-in">
      <ol className="mt-1 mb-3 ml-[6px] border-l border-edge text-sm text-soft" data-testid="steps">
        {steps.map((step, i) => {
          const current = running && i === steps.length - 1
          return <li key={i} className={cn('relative py-[3px] pl-4', current && 'text-ink')}>
            <span aria-hidden className={cn('absolute top-[8px] -left-[3.5px] size-1.5 rounded-full ring-2 ring-surface',
              current ? 'bg-accent' : 'bg-faint')} />
            {step}
          </li>
        })}
      </ol>
    </CollapsibleContent>
  </Collapsible>
}

interface TurnProps {
  message: ResearchMessage
  index: number
  running: boolean
  locked: boolean
  courseOnly: boolean
  onOpen: (selection: Selection) => void
}

const Turn = memo(function Turn({ message, index, running, locked, courseOnly, onOpen }: TurnProps) {
  const { question, attachmentNames, answer, steps, sources } = message
  const citations = useMemo(() => ({ sources, courseOnly }), [sources, courseOnly])
  const open = (at: number) => { if (sources[at]) onOpen({ source: sources[at], index }) }
  const asked = !!question || attachmentNames.length > 0
  return <section data-turn={index} data-testid="turn" className="mt-4">
    <Prompt text={question} files={attachmentNames} locked={locked}
      onCopy={running ? undefined : () => act(index, 'copyPrompt')} onEdit={() => act(index, 'edit')} />
    <div className={cn(asked && 'mt-3')}>
      <Work steps={steps} running={running} />
      <Answer text={answer} live={running ? streams.research : undefined} citations={citations} onSource={open} />
    </div>
    {message.incomplete && <p className="notice mt-2.5 flex items-start gap-1.5 text-sm text-warn">
      <CircleAlert size={14} strokeWidth={1.75} className="mt-px shrink-0" aria-hidden />
      No course page was opened for this reply.
    </p>}
    {sources.length > 0 && <div className="sources mt-3 flex flex-wrap gap-1.5" data-testid="sources">
      {sources.map((source, i) => <button key={sourceKey(source)} type="button" onClick={() => open(i)}
        aria-label={`Open source ${i + 1}: ${source.title}, page ${source.page}`}
        className={'press flex h-7 max-w-full items-center gap-1.5 rounded-[7px] border border-line pr-2.5 pl-1.5 text-sm ' +
          'text-ink hover:border-edge hover:bg-hover active:bg-press'}>
        <span className={'grid h-4 min-w-4 place-items-center rounded-[5px] bg-accent-fill px-1 text-[10.5px] leading-none font-semibold ' +
          'text-accent tabular-nums'}>{i + 1}</span>
        <span className="truncate">{source.title}</span>
        <span className="shrink-0 text-faint tabular-nums">p. {source.page}</span>
      </button>)}
    </div>}
    <div className={cn('actions mt-1 -ml-1.5 flex h-7 items-center', running && 'invisible')}>
      <CopyButton className="copy" label="Copy answer" onCopy={() => act(index, 'copy')} />
      <IconButton className="retry" icon={RotateCw} iconClass="size-[15px]" label="Regenerate answer" disabled={locked}
        onClick={() => act(index, 'retry')} />
      <Versions selected={message.selected} count={message.count} locked={locked} onMove={step => act(index, step)} />
    </div>
  </section>
})

function FolderRow({ research, removable }: { research: ResearchState; removable: boolean }) {
  const { phase, folderName, folderCount } = research
  const indexing = phase === 'indexing'
  const blocked = phase === 'blocked'
  return <div className="folder flex h-9 items-center gap-2" data-testid="folder">
    {indexing ? <Spinner size={15} className="text-accent" />
      : <Folder size={15} strokeWidth={1.75} className={cn('shrink-0', blocked ? 'text-warn' : 'text-accent')} aria-hidden />}
    <span className="min-w-0 truncate font-medium">{folderName}</span>
    <span className={cn('min-w-0 flex-1 truncate text-sm tabular-nums', blocked ? 'text-warn' : 'text-soft')}
      role={indexing ? 'status' : undefined}>{indexing ? 'Indexing on this Mac…' : folderCount}</span>
    {removable && <IconButton dense icon={X} label="Remove folder" onClick={() => sendPanel({ type: 'research.removeFolder' })} />}
  </div>
}

function Setup({ research }: { research: ResearchState }) {
  const { phase, folderName, subject, webSearchEnabled: web, providerLabel } = research
  const blocked = phase === 'blocked'
  const indexing = phase === 'indexing'
  const title = blocked ? 'Choose another folder' : folderName ? 'Ask about your files' : subject ? 'Check this answer' : 'Search your notes'
  const text = blocked ? 'You can also remove the folder and continue without it.'
    : folderName ? `${providerLabel} can request file names, excerpts and pages, and run scripts on the text.`
    : 'Add a folder of PDFs, Markdown or text files.'
  const Web = web ? Globe : GlobeOff
  return <div className="setup m-auto flex w-full max-w-[264px] flex-col items-center py-4 text-center">
    <BookOpen size={26} strokeWidth={1.5} className={blocked ? 'text-warn' : 'text-accent'} aria-hidden />
    <h1 className="mt-2.5 text-xl font-semibold tracking-[-0.015em]">{title}</h1>
    <p className="mt-1 text-pretty text-soft">{text}</p>
    {(!folderName || blocked) && <Button size="lg" className="choose mt-4" onClick={() => sendPanel({ type: 'research.chooseFolder' })}>
      <FolderPlus size={15} strokeWidth={1.75} aria-hidden />Choose Folder…
    </Button>}
    {!blocked && !indexing && <p className="web mt-4 flex items-center gap-1.5 text-sm text-faint">
      <Web size={13} strokeWidth={1.75} className="shrink-0" aria-hidden />
      {web ? folderName ? 'Web on · Searches can include file details' : 'Web on · Bash available' : 'Web off · Bash available'}
    </p>}
  </div>
}

export function ResearchHeader({ research }: { research: ResearchState }) {
  return <PaneHeader>
    <BookOpen size={17} strokeWidth={1.75} className="mr-1.5 shrink-0 text-accent" aria-hidden />
    <h2 className="mr-2 shrink-0 text-base font-semibold tracking-[-0.01em]">Research</h2>
    <span className="min-w-0 truncate text-sm text-soft">{research.effortLabel}</span>
    <span className="min-w-1 flex-1" />
    <IconButton icon={X} label="Close Research" onClick={() => sendPanel({ type: 'closeResearch' })} />
  </PaneHeader>
}

const bytes = (text: string) => new TextEncoder().encode(text).length

export function ResearchPane({ research, split, viewer, onView }: {
  research: ResearchState
  split: boolean
  viewer: Selection | null
  onView: (selection: Selection | null) => void
}) {
  const scroll = useThreadScroll('research')
  const field = useRef<HTMLTextAreaElement>(null) as RefObject<HTMLTextAreaElement | null>
  const draft = useDraft(research.draft, research.draftRevision, pushDraft, field)
  const submitting = useRef(false)
  const { messages, phase, folderName, subject, mic, attachments } = research

  const first = !messages.length
  const recording = !!mic?.active
  const busy = researchBusy(research)
  const locked = busy || recording
  const blocked = phase === 'blocked'
  const steering = phase === 'running' && !first
  const current = messages.at(-1)
  const filled = !!draft.value.trim()
  const amended = steering ? [current!.question, draft.value.trim()].filter(Boolean).join('\n') : draft.value
  const tooLong = bytes(amended) >= 32000 || bytes(draft.value) >= 32000
  // The question carried over from Quick is enough to begin.
  const useSubject = first && !!subject && !filled
  const canSubmit = !blocked && !tooLong && !recording &&
    (steering ? filled : !busy && (useSubject || filled || attachments.length > 0))

  async function submit() {
    if (!canSubmit || submitting.current) return
    submitting.current = true
    const text = draft.value
    draft.submitted(text)
    try {
      const accepted = await (steering
        ? sendPanelBool({ type: 'research.steer', text, messageId: current!.id })
        : sendPanelBool({ type: 'research.send', text }))
      if (accepted) draft.cleared(text)
    } finally { submitting.current = false }
  }

  return <>
    <div className="flex min-h-0 flex-1 flex-col" inert={!!viewer}>
      {split && <ResearchHeader research={research} />}
      <main ref={scroll} data-testid="research-thread" className="scroll-lane flex min-h-0 flex-1 flex-col pr-[9px] pl-[18px]">
        {(subject || folderName) && <div className="shrink-0 border-b border-line py-0.5">
          {subject && <div className="context flex h-9 items-center gap-2 text-soft" data-testid="context">
            <MessageSquareText size={15} strokeWidth={1.75} className="shrink-0 text-faint" aria-hidden />
            <span className="truncate"><span className="sr-only">From Quick: </span>{subject}</span>
          </div>}
          {folderName && <FolderRow research={research} removable={first && !busy} />}
        </div>}
        {first && !research.stoppedPrompt && <Setup research={research} />}
        {messages.map((message, index) => <Turn key={index} message={message} index={index} locked={locked}
          running={phase === 'running' && index === messages.length - 1} courseOnly={!!folderName && !research.webSearchEnabled}
          onOpen={onView} />)}
        {!first && <div className="h-3 shrink-0" />}
      </main>
      <div className="flex shrink-0 flex-col pt-2">
        {research.stoppedPrompt && <StoppedPrompt text={research.stoppedPrompt} locked={locked}
          onCopy={() => sendPanelBool({ type: 'research.copyStopped' })} onEdit={() => sendPanel({ type: 'research.editStopped' })} />}
        {(research.error || tooLong) && <ErrorNotice>{tooLong ? 'Shorten your question.' : research.error}</ErrorNotice>}
        {recording && <RecordingBar recording={mic!.ready} timer={mic!.label} source="Microphone" action="Transcribe" ready={mic!.ready}
          caption={mic!.ready ? `Transcribe sends audio to ${research.providerLabel} and adds the text to your draft.` : undefined}
          onCancel={() => sendPanel({ type: 'research.micCancel' })} onFinish={() => sendPanel({ type: 'research.micFinish' })} />}
        <Composer field={field} label="Research question" value={draft.value} onChange={draft.change} onSubmit={submit} hidden={recording}
          placeholder={steering ? 'Refine this answer…' : !first ? 'Ask a follow-up…' : subject ? 'Add instructions…' : 'Ask a question…'}
          canSubmit={canSubmit} steering={steering} sendLabel={first ? 'Start research' : 'Send'} sendText={useSubject ? 'Start' : undefined}
          busy={busy} importing={phase === 'importing'} onStop={() => sendPanel({ type: 'research.stop' })}
          onDictate={() => sendPanel({ type: 'research.micStart' })}
          attachLabel={first && !folderName ? 'Attach images or documents' : 'Attach images'} attachDisabled={busy}
          onAttach={() => sendPanel({ type: 'research.attach' })}
          attachments={attachments.length > 0 && <div data-testid="attachments"
            className="attachments mb-1 flex gap-1.5 overflow-x-auto p-1 [scrollbar-width:none]">
            {attachments.map((name, index) => <span key={index}
              className="flex h-6 max-w-[200px] shrink-0 items-center gap-1.5 rounded-[6px] bg-fill pr-1 pl-2 text-sm text-ink">
              <Image size={13} strokeWidth={1.75} className="shrink-0 text-faint" aria-hidden />
              <span className="truncate">{name}</span>
              <RemoveButton label={`Remove ${name}`} disabled={locked} className="text-faint hover:bg-press hover:text-ink"
                onClick={() => sendPanel({ type: 'research.detach', index })} />
            </span>)}
          </div>} />
      </div>
    </div>
    {viewer && <PageViewer key={viewer.index + sourceKey(viewer.source)} selection={viewer} onBack={() => onView(null)} />}
  </>
}
