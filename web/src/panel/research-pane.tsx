import {
  BookOpen, Check, ChevronRight, CircleAlert, Folder, FolderPlus, Globe, GlobeOff, Image, MessageSquareText, RotateCw, X,
} from 'lucide-react'
import { memo, useMemo, useRef, useState, type RefObject } from 'react'
import type { ResearchMessage, ResearchMessageAction, ResearchState } from '../bridge/types'
import { Answer } from '../components/answer'
import { Composer, RemoveButton } from '../components/composer'
import { CopyButton } from '../components/copy-button'
import { Capsule, Dock } from '../components/dock'
import { IconButton } from '../components/icon-button'
import { ErrorNotice } from '../components/notice'
import { PaneBar } from '../components/pane-bar'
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
import { PageViewer, selectPage, type Selection } from './page-viewer'
import { streams } from './store'

const act = (index: number, action: ResearchMessageAction) => sendPanelBool({ type: 'research.messageAction', index, action })
const pushDraft = (text: string) => { void sendPanel({ type: 'research.setDraft', text }) }

export const researchBusy = ({ phase }: ResearchState) =>
  phase === 'running' || phase === 'indexing' || phase === 'importing'

function Work({ steps, running }: { steps: string[]; running: boolean }) {
  const [open, setOpen] = useState(false)
  if (!steps.length && !running) return null
  const label = running ? steps.at(-1) || 'Thinking…' : `${steps.length} ${steps.length === 1 ? 'step' : 'steps'}`
  return <Collapsible open={open} onOpenChange={setOpen}>
    <CollapsibleTrigger asChild>
      <Button variant="ghost" disabled={!steps.length}
        className="work -ml-2 h-[30px] max-w-[calc(100%+8px)] rounded-full px-2 disabled:opacity-100">
        {running ? <Spinner size={16} className="mx-px text-accent" />
          : <span className="grid size-[18px] shrink-0 place-items-center rounded-full bg-solid text-on-solid" aria-hidden>
            <Check size={12} strokeWidth={3} /></span>}
        <span className="truncate" role={running ? 'status' : undefined}>{label}</span>
        <ChevronRight size={14} strokeWidth={2} aria-hidden
          className={cn('text-faint transition-[rotate] duration-200 ease-sheet', open && 'rotate-90', !steps.length && 'invisible')} />
      </Button>
    </CollapsibleTrigger>
    <CollapsibleContent forceMount inert={!open} className="fold"><div>
      <ol className="grid gap-1.5 pt-1.5 pb-3 pl-[9px] text-sm text-soft" data-testid="steps">
        {steps.map((step, i) => {
          const current = running && i === steps.length - 1
          return <li key={i} className={cn('relative pl-[17px]', current && 'text-ink')}>
            <span aria-hidden className={cn('absolute top-[5.5px] -left-[2.5px] size-[5px] rounded-full', current ? 'bg-accent' : 'bg-faint')} />
            {step}
          </li>
        })}
      </ol>
    </div></CollapsibleContent>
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
  const { question, previews, attachmentNames, answer, steps, sources } = message
  const citations = useMemo(() => ({ sources, courseOnly }), [sources, courseOnly])
  const open = (at: number, from: HTMLElement) => { if (sources[at]) onOpen(selectPage(sources[at], index, from)) }
  const asked = !!question || previews.length > 0 || attachmentNames.length > 0
  return <section data-turn={index} data-testid="turn" className="mt-6 flex-none first:mt-0">
    <Prompt size="report" text={question} previews={previews} files={previews.length ? [] : attachmentNames} locked={locked}
      onCopy={running ? undefined : () => act(index, 'copyPrompt')} onEdit={() => act(index, 'edit')} />
    <div className={cn(asked && 'mt-2')}>
      <Work steps={steps} running={running} />
      <div className="h-1.5" />
      <Answer text={answer} live={running ? streams.research : undefined} citations={citations} onSource={open} />
    </div>
    {message.incomplete && <p className="notice mt-2.5 flex items-start gap-1.5 text-sm text-warn">
      <CircleAlert size={14} strokeWidth={1.75} className="mt-px shrink-0" aria-hidden />
      No course page was opened for this reply.
    </p>}
    {sources.length > 0 && <div className="sources mt-3 flex flex-wrap gap-1.5" data-testid="sources">
      {sources.map((source, i) => <button key={sourceKey(source)} type="button" onClick={event => open(i, event.currentTarget)}
        aria-label={`Open source ${i + 1}: ${source.title}, page ${source.page}`}
        className={'press flex h-7 max-w-full items-center gap-[7px] rounded-[9px] bg-hover pr-2.5 pl-1.5 text-sm ' +
          'text-soft hover:bg-press hover:text-ink active:bg-edge'}>
        <span className={'grid h-[17px] min-w-[17px] place-items-center rounded-[6px] bg-accent-fill px-1 text-[11px] leading-none ' +
          'font-[620] text-accent-ink tabular-nums'}>{i + 1}</span>
        <span className="truncate">{source.title}</span>
        <span className="shrink-0 tabular-nums">p. {source.page}</span>
      </button>)}
    </div>}
    <div className={cn('actions mt-1.5 -ml-2 flex h-[34px] items-center', running && 'invisible')}>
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
  return <div className="folder flex h-[34px] items-center gap-2" data-testid="folder">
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
  return <div className="setup m-auto flex w-full max-w-[280px] flex-col items-center py-4 text-center">
    <BookOpen size={28} strokeWidth={1.5} className={blocked ? 'text-warn' : 'text-accent'} aria-hidden />
    <h1 className="mt-2.5 text-[20px] leading-[25px] font-[620] tracking-[-0.017em]">{title}</h1>
    <p className="mt-1.5 text-pretty text-soft">{text}</p>
    {(!folderName || blocked) && <Button variant="tint" size="lg" className="choose mt-4" onClick={() => sendPanel({ type: 'research.chooseFolder' })}>
      <FolderPlus size={16} strokeWidth={1.75} aria-hidden />Choose Folder…
    </Button>}
    {!blocked && !indexing && <p className="web mt-4 flex items-center gap-1.5 text-sm text-faint">
      <Web size={13} strokeWidth={1.75} className="shrink-0" aria-hidden />
      {web ? folderName ? 'Web on · Searches can include file details' : 'Web on · Bash available' : 'Web off · Bash available'}
    </p>}
  </div>
}

export function ResearchHeader({ research }: { research: ResearchState }) {
  return <PaneBar>
    <h2 className="mr-2 shrink-0 font-[620] tracking-[-0.006em]">Research</h2>
    <span className="min-w-0 truncate text-soft">{research.effortLabel}</span>
    <span className="min-w-1 flex-1" />
    <IconButton icon={X} label="Close Research" onClick={() => sendPanel({ type: 'closeResearch' })} />
  </PaneBar>
}

const bytes = (text: string) => new TextEncoder().encode(text).length

export function ResearchPane({ research, split, viewer, closing, onView, onBack, onClosed }: {
  research: ResearchState
  split: boolean
  viewer: Selection | null
  // The page is on its way out and the report already takes input again.
  closing: boolean
  onView: (selection: Selection) => void
  onBack: () => void
  onClosed: () => void
}) {
  const scroll = useThreadScroll('research')
  const field = useRef<HTMLTextAreaElement>(null) as RefObject<HTMLTextAreaElement | null>
  const draft = useDraft(research.draft, research.draftRevision, pushDraft, field)
  const submitting = useRef(false)
  const { messages, phase, folderName, subject, mic, attachments, attachmentPreviews } = research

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
    <div className="absolute inset-0" inert={!!viewer && !closing}>
      <main ref={scroll} data-testid="research-thread" className="thread">
        <div className="thread-inner">
          {(subject || folderName) && <div className="mb-4 shrink-0 rounded-[12px] bg-hover py-0.5 pr-1.5 pl-3">
            {subject && <div className="context flex h-[34px] items-center gap-2 text-soft" data-testid="context">
              <MessageSquareText size={15} strokeWidth={1.75} className="shrink-0 text-faint" aria-hidden />
              <span className="truncate"><span className="sr-only">From Quick: </span>{subject}</span>
            </div>}
            {folderName && <FolderRow research={research} removable={first && !busy} />}
          </div>}
          {first && !research.stoppedPrompt && <Setup research={research} />}
          {messages.map((message, index) => <Turn key={index} message={message} index={index} locked={locked}
            running={phase === 'running' && index === messages.length - 1} courseOnly={!!folderName && !research.webSearchEnabled}
            onOpen={onView} />)}
        </div>
      </main>
      {split && <ResearchHeader research={research} />}
      <Dock>
        {research.stoppedPrompt && <StoppedPrompt text={research.stoppedPrompt} locked={locked}
          onCopy={() => sendPanelBool({ type: 'research.copyStopped' })} onEdit={() => sendPanel({ type: 'research.editStopped' })} />}
        {(research.error || tooLong) && <ErrorNotice>{tooLong ? 'Shorten your question.' : research.error}</ErrorNotice>}
        <Capsule>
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
              className={cn('attachments flex overflow-x-auto [scrollbar-width:none]',
                attachmentPreviews.length > 0 ? 'gap-2.5 px-1.5 pt-2 pb-1.5' : 'gap-1.5 px-1.5 pt-1.5 pb-1.5')}>
              {attachmentPreviews.length > 0
                ? attachmentPreviews.map((image, index) => <div key={image.id} className="relative shrink-0">
                  <img src={'data:image/jpeg;base64,' + image.preview} alt={attachments[index] ?? `Attachment ${index + 1}`} draggable={false}
                    className="h-12 w-[72px] rounded-[8px] bg-fill object-cover object-top shadow-[0_0_0_0.5px_var(--color-edge)]" />
                  <RemoveButton label={`Remove ${attachments[index] ?? `attachment ${index + 1}`}`} disabled={locked}
                    className="absolute -top-1.5 -right-1.5 bg-ink text-sheet active:bg-soft"
                    onClick={() => sendPanel({ type: 'research.detach', index })} />
                </div>)
                : attachments.map((name, index) => <span key={index}
                  className="flex h-[26px] max-w-[200px] shrink-0 items-center gap-1.5 rounded-[9px] bg-hover pr-1 pl-2 text-sm text-ink">
                  <Image size={13} strokeWidth={1.75} className="shrink-0 text-faint" aria-hidden />
                  <span className="truncate">{name}</span>
                  <RemoveButton label={`Remove ${name}`} disabled={locked} className="text-faint hover:bg-press hover:text-ink active:bg-edge"
                    onClick={() => sendPanel({ type: 'research.detach', index })} />
                </span>)}
            </div>} />
        </Capsule>
      </Dock>
    </div>
    {viewer && <PageViewer key={viewer.index + sourceKey(viewer.source)} selection={viewer} closing={closing} under={!split}
      onBack={onBack} onClosed={onClosed} />}
  </>
}
