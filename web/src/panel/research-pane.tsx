import {
  BookOpen, Check, ChevronRight, CircleAlert, Folder, FolderPlus, Folders, Globe, GlobeOff, MessageSquareText, Plus, RotateCw, X,
} from 'lucide-react'
import { memo, useMemo, useRef, useState, type RefObject } from 'react'
import type { CourseFolderItem, ResearchMessage, ResearchMessageAction, ResearchState } from '../bridge/types'
import { Answer } from '../components/answer'
import { Composer, DraftImages, RemoveButton } from '../components/composer'
import { CopyButton } from '../components/copy-button'
import { DictationBar } from '../components/dictation-bar'
import { Capsule, Dock } from '../components/dock'
import { IconButton } from '../components/icon-button'
import { ErrorNotice } from '../components/notice'
import { PaneBar } from '../components/pane-bar'
import { Prompt } from '../components/prompt'
import { Spinner } from '../components/spinner'
import { StoppedPrompt } from '../components/stopped'
import { Button } from '../components/ui/button'
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from '../components/ui/collapsible'
import { Tooltip } from '../components/ui/tooltip'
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
  // Sources name their folder once there is more than one.
  manyFolders: boolean
  onOpen: (selection: Selection) => void
}

const Turn = memo(function Turn({ message, index, running, locked, courseOnly, manyFolders, onOpen }: TurnProps) {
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
        aria-label={`Open source ${i + 1}: ${source.title}${manyFolders && source.folder ? `, ${source.folder}` : ''}, page ${source.page}`}
        className={'press flex h-7 max-w-full items-center gap-[7px] rounded-[9px] bg-hover pr-2.5 pl-1.5 text-sm ' +
          'text-soft hover:bg-press hover:text-ink active:bg-edge'}>
        <span className={'grid h-[17px] min-w-[17px] place-items-center rounded-[6px] bg-accent-fill px-1 text-[11px] leading-none ' +
          'font-[620] text-accent-ink tabular-nums'}>{i + 1}</span>
        <span className="truncate">{source.title}</span>
        {manyFolders && source.folder && <span className="max-w-[35%] shrink-0 truncate text-faint" data-testid="source-folder">{source.folder}</span>}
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

const troubled = ({ status }: CourseFolderItem) => status === 'unavailable' || status === 'empty'

// Documents picked for one chat have a name and a count but no folder behind them.
const hasFiles = ({ folders, folderName }: ResearchState) => folders.length > 0 || !!folderName

const addFolders = () => { void sendPanel({ type: 'research.chooseFolder' }) }

function FolderChip({ folder, editable }: { folder: CourseFolderItem; editable: boolean }) {
  const { id, name, detail, status } = folder
  const warn = troubled(folder)
  return <li className={cn('flex h-[26px] max-w-full min-w-0 items-center gap-1.5 rounded-[8px] pl-2 text-sm',
    warn ? 'bg-warn-fill text-warn' : 'bg-hover text-ink', editable ? 'pr-1' : 'pr-2')} data-testid="folder-chip" data-status={status}>
    <Tooltip label={detail}>
      <span className="flex min-w-0 items-center gap-1.5">
        {status === 'indexing' ? <Spinner size={12} className="text-accent" />
          : warn && <CircleAlert size={12} strokeWidth={2} className="shrink-0" aria-hidden />}
        <span className="truncate">{name}</span>
        <span className="sr-only">{detail}</span>
      </span>
    </Tooltip>
    {editable && <RemoveButton label={`Remove folder ${name}`} onClick={() => sendPanel({ type: 'research.removeFolder', id })}
      className={cn('relative shrink-0 after:absolute after:-inset-1 hover:bg-press active:bg-edge', warn ? 'text-warn' : 'text-faint hover:text-ink')} />}
  </li>
}

function Files({ research, removable }: { research: ResearchState; removable: boolean }) {
  const { phase, folderName, folderCount, folders, canEditFolders } = research
  const only = folders.length === 1 ? folders[0] : null
  const many = folders.length > 1
  const indexing = phase === 'indexing' || only?.status === 'indexing'
  const warn = phase === 'blocked' || (!!only && troubled(only))
  const Icon = many ? Folders : Folder
  return <div className="folder" data-testid="folder">
    <div className="flex h-[34px] items-center gap-2">
      {indexing ? <Spinner size={15} className="text-accent" />
        : <Icon size={15} strokeWidth={1.75} className={cn('shrink-0', warn ? 'text-warn' : 'text-accent')} aria-hidden />}
      <span className={cn('truncate font-medium', many ? 'shrink-0' : 'min-w-0')}>{many ? `${folders.length} folders` : only?.name ?? folderName}</span>
      <span className={cn('min-w-0 flex-1 truncate text-sm tabular-nums', warn ? 'text-warn' : 'text-soft')}
        role={indexing ? 'status' : undefined}>{indexing ? 'Indexing on this Mac…' : folderCount || only?.detail}</span>
      {folders.length > 0 && canEditFolders && <IconButton dense icon={Plus} label="Add folders" onClick={addFolders} />}
      {only ? canEditFolders && <IconButton dense icon={X} label="Remove folder" className="-ml-1.5"
        onClick={() => sendPanel({ type: 'research.removeFolder', id: only.id })} />
        : !many && removable && <IconButton dense icon={X} label="Remove documents" onClick={() => sendPanel({ type: 'research.removeFolder' })} />}
    </div>
    {many && <ul className="flex flex-wrap gap-1.5 pr-1.5 pb-2.5" aria-label="Folders">
      {folders.map(folder => <FolderChip key={folder.id} folder={folder} editable={canEditFolders} />)}
    </ul>}
  </div>
}

function Setup({ research }: { research: ResearchState }) {
  const { phase, subject, webSearchEnabled: web, providerLabel } = research
  const blocked = phase === 'blocked'
  const indexing = phase === 'indexing'
  const files = hasFiles(research)
  const title = blocked ? 'Choose another folder' : files ? 'Ask about your files' : subject ? 'Check this answer' : 'Search your notes'
  const text = blocked ? 'You can also remove the folder and continue without it.'
    : files ? `${providerLabel} can request file names, excerpts and pages, and run scripts on the text.`
    : 'Add folders of PDFs, Markdown or text files.'
  const Web = web ? Globe : GlobeOff
  return <div className="setup m-auto flex w-full max-w-[280px] flex-col items-center py-4 text-center">
    <BookOpen size={28} strokeWidth={1.5} className={blocked ? 'text-warn' : 'text-accent'} aria-hidden />
    <h1 className="mt-2.5 text-[20px] leading-[25px] font-[620] tracking-[-0.017em]">{title}</h1>
    <p className="mt-1.5 text-pretty text-soft">{text}</p>
    {(!files || blocked) && <Button variant="tint" size="lg" className="choose mt-4" onClick={addFolders}>
      <FolderPlus size={16} strokeWidth={1.75} aria-hidden />{blocked ? 'Choose Folder…' : 'Add Folder…'}
    </Button>}
    {!blocked && !indexing && <p className="web mt-4 flex items-center gap-1.5 text-sm text-faint">
      <Web size={13} strokeWidth={1.75} className="shrink-0" aria-hidden />
      {web ? files ? 'Web on · Searches can include file details' : 'Web on · Bash available' : 'Web off · Bash available'}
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
  const withFiles = hasFiles(research)
  const { messages, phase, folders, subject, mic, attachments, attachmentPreviews } = research

  const first = !messages.length
  const recording = !!mic?.active
  const dictationPhase = mic?.active ? mic.phase : null
  const inlineDictation = dictationPhase === 'recording' || dictationPhase === 'transcribing'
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

  function submit() {
    if (!canSubmit) return
    void draft.submit(text => steering
      ? sendPanelBool({ type: 'research.steer', text, messageId: current!.id })
      : sendPanelBool({ type: 'research.send', text }))
  }

  return <>
    <div className="absolute inset-0" inert={!!viewer && !closing}>
      <main ref={scroll} data-testid="research-thread" className="thread">
        <div className="thread-inner">
          {(subject || withFiles) && <div className="mb-4 shrink-0 rounded-[12px] bg-hover py-0.5 pr-1.5 pl-3">
            {subject && <div className="context flex h-[34px] items-center gap-2 text-soft" data-testid="context">
              <MessageSquareText size={15} strokeWidth={1.75} className="shrink-0 text-faint" aria-hidden />
              <span className="truncate"><span className="sr-only">From Quick: </span>{subject}</span>
            </div>}
            {withFiles && <Files research={research} removable={first && !busy} />}
          </div>}
          {first && !research.stoppedPrompt && <Setup research={research} />}
          {messages.map((message, index) => <Turn key={index} message={message} index={index} locked={locked}
            running={phase === 'running' && index === messages.length - 1} courseOnly={withFiles && !research.webSearchEnabled}
            manyFolders={folders.length > 1} onOpen={onView} />)}
        </div>
      </main>
      {split && <ResearchHeader research={research} />}
      <Dock>
        {research.stoppedPrompt && <StoppedPrompt text={research.stoppedPrompt} locked={locked}
          onCopy={() => sendPanelBool({ type: 'research.copyStopped' })} onEdit={() => sendPanel({ type: 'research.editStopped' })} />}
        {(research.error || tooLong) && <ErrorNotice>{tooLong ? 'Shorten your question.' : research.error}</ErrorNotice>}
        <Capsule>
          {inlineDictation && <DictationBar pane="research" phase={dictationPhase} provider={research.providerLabel} canSend={dictationPhase === 'recording' && !blocked && !tooLong}
            onCancel={() => sendPanel({ type: 'research.micCancel' })}
            onStop={() => sendPanel({ type: 'research.micFinish' })}
            onSend={() => sendPanel({ type: 'research.micSend' })}
            attachments={<DraftImages images={attachmentPreviews} names={attachments} disabled={locked}
              onRemove={key => sendPanel({ type: 'research.detach', key })} />} />}
          <Composer field={field} label="Research question" value={draft.value} onChange={draft.change} onSubmit={submit} hidden={inlineDictation}
            placeholder={steering ? 'Refine this answer…' : !first ? 'Ask a follow-up…' : subject ? 'Add instructions…' : 'Ask a question…'}
            canSubmit={canSubmit} steering={steering} sendLabel={first ? 'Start research' : 'Send'} sendText={useSubject ? 'Start' : undefined}
            busy={busy} importing={phase === 'importing'} onStop={() => sendPanel({ type: 'research.stop' })}
            onDictate={() => sendPanel({ type: 'research.micStart' })}
            dictateConnecting={dictationPhase === 'connecting'} onCancelDictate={() => sendPanel({ type: 'research.micCancel' })}
            attachLabel={first && !withFiles ? 'Attach images or documents' : 'Attach images'} attachDisabled={busy}
            onAttach={() => sendPanel({ type: 'research.attach' })}
            attachments={<DraftImages images={attachmentPreviews} names={attachments} disabled={locked}
              onRemove={key => sendPanel({ type: 'research.detach', key })} />} />
        </Capsule>
      </Dock>
    </div>
    {viewer && <PageViewer key={viewer.index + sourceKey(viewer.source)} selection={viewer} closing={closing} under={!split}
      folder={folders.length > 1 ? viewer.source.folder : null}
      onBack={onBack} onClosed={onClosed} />}
  </>
}
