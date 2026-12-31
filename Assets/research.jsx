import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { ArrowLeft, ArrowUp, BookOpen, Check, ChevronDown, ChevronRight, Copy, Mic, Pencil, ChevronLeft, Paperclip, RotateCw,
  FileText, Folder, FolderPlus, Globe, LoaderCircle, Minus, Plus, Square, X } from 'lucide-react'

const send = (command, text = '', index = -1, messageID = '') =>
  window.webkit.messageHandlers.study.postMessage({command, text, index, messageID})
const keyOf = page => page.document + ':' + page.page

function Icon({title, children, ...props}) {
  return <button type="button" title={title} aria-label={title} className="icon" {...props}>{children}</button>
}

function Answer({message, running, open, course}) {
  const ref = useRef(null)
  const {answer, sources} = message
  useLayoutEffect(() => {
    const el = ref.current
    window.showAnswer(answer, !running, el)
    // Bind only the references that the host has independently observed.
    for (const link of el.querySelectorAll('a')) {
      if (course || /\[D\d+:\d+\]/.test(link.textContent)) link.replaceWith(...link.childNodes)
    }
    const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT)
    const nodes = []
    while (walker.nextNode()) {
      const node = walker.currentNode
      if (!node.parentElement.closest('a,code,pre,.katex') && /\[D\d+:\d+\]/.test(node.data)) nodes.push(node)
    }
    for (const node of nodes) {
      node.replaceWith(...node.data.split(/(\[D\d+:\d+\])/).map((part,i) => {
        if (!(i % 2)) return part
        const found = sources.findIndex(source => keyOf(source) === part.slice(1,-1))
        if (found < 0) return running ? part : '(page unverified)'
        const page = sources[found]
        const link = document.createElement('button')
        link.className = 'cite'
        link.title = page.title + ' · p. ' + page.page
        link.textContent = String(found + 1)
        link.setAttribute('aria-label', link.title)
        link.dataset.source = found
        return link
      }))
    }
  }, [answer, running, course, sources.map(keyOf).join(',')])
  return <article ref={ref} onClick={e => {
    const n = e.target.dataset.source
    if (n !== undefined && sources[n]) open(sources[n])
  }} />
}

function Work({steps, running}) {
  const [expanded, setExpanded] = useState(false)
  if (!steps.length && !running) return null
  const label = running ? steps.at(-1) || 'Thinking…' : steps.length + (steps.length === 1 ? ' step' : ' steps')
  return <>
    <button className="work" disabled={!steps.length} aria-expanded={expanded}
      onClick={() => setExpanded(!expanded)}>
      {running ? <LoaderCircle className="spin"/> : <Check/>}
      <span>{label}</span>{!!steps.length && (expanded ? <ChevronDown/> : <ChevronRight/>)}
    </button>
    {expanded && <ol>{steps.map((text,i) => <li key={i}>{text}</li>)}</ol>}
  </>
}

function PromptActions({index, locked}) {
  const [copied,setCopied] = useState(false)
  useEffect(() => {
    if (!copied) return
    const timer = setTimeout(() => setCopied(false), 1400)
    return () => clearTimeout(timer)
  }, [copied])
  const stopped = index === undefined
  return <div className="prompt-actions">
    <Icon title={copied ? 'Copied' : 'Copy message'} onClick={async () =>
      setCopied(await send(stopped ? 'copyStopped' : 'copyPrompt','',index))}>
      {copied ? <Check/> : <Copy/>}
    </Icon>
    <Icon disabled={locked} title={stopped ? 'Edit stopped message' : 'Edit message'}
      onClick={() => send(stopped ? 'editStopped' : 'edit','',index)}><Pencil/></Icon>
  </div>
}

function Message({message, index, running, locked, onOpen, course}) {
  const [copied,setCopied] = useState(false)
  const open = source => onOpen({source,index})
  useEffect(() => {
    if (!copied) return
    const timer = setTimeout(() => setCopied(false), 1400)
    return () => clearTimeout(timer)
  }, [copied])
  return <section>
    {(message.question || message.names.length > 0) && <div className="prompt">
      <div className="question">{message.names.map((name,i) => <small key={i}>{name}</small>)}{message.question}</div>
      <PromptActions index={index} locked={locked}/>
    </div>}
    <Work steps={message.steps} running={running}/>
    <Answer course={course} message={message} running={running} open={open}/>
    {message.incomplete && <p className="notice">No course page opened for this reply.</p>}
    {!!message.sources.length && <div className="sources">
      {message.sources.map((page,i) =>
        <button key={keyOf(page)} onClick={() => open(page)} title={page.title}>
          <b>{i + 1}</b><span>{page.title}</span><em>p. {page.page}</em>
        </button>)}
    </div>}
    {!running && <div className="actions"><Icon title={copied ? 'Copied' : 'Copy answer'}
      onClick={async () => setCopied(await send('copy','',index))}>{copied ? <Check/> : <Copy/>}</Icon>
      <Icon title="Regenerate answer" disabled={locked} onClick={() => send('retry','',index)}><RotateCw/></Icon>
      {message.count > 1 && <>
        <Icon title="Previous version" disabled={locked || !message.selected} onClick={() => send('previous','',index)}><ChevronLeft/></Icon>
        <small>{message.selected+1} / {message.count}</small>
        <Icon title="Next version" disabled={locked || message.selected+1===message.count} onClick={() => send('next','',index)}><ChevronRight/></Icon>
      </>}
    </div>}
  </section>
}

function Scan({result, title, zoom}) {
  const canvas = useRef(null)
  const [failed, setFailed] = useState(false)
  useEffect(() => {
    const image = new Image()
    image.src = 'data:image/jpeg;base64,' + result.image
    const el = canvas.current
    let active = true
    image.decode().then(() => {
      if (!active) return
      el.width = image.naturalWidth
      el.height = image.naturalHeight
      el.getContext('2d', {willReadFrequently:true}).drawImage(image,0,0)
    }).catch(() => { if (active) setFailed(true) })
    return () => { active = false }
  }, [result])
  if (failed) return result.text || 'Page unavailable.'
  return <canvas ref={canvas} style={{width:zoom*100+'%'}} role="img" aria-label={result.text || title}/>
}

function Page({selection, back}) {
  const {source,index} = selection
  const [result, setResult] = useState(null)
  const [zoom, setZoom] = useState(1)
  useEffect(() => {
    let current = true
    send('page',keyOf(source),index).then(value => { if (current) setResult(value) })
    return () => { current = false }
  }, [selection])
  return <div className="viewer">
    <header>
      <Icon title="Back to research" onClick={back}><ArrowLeft/></Icon>
      <span>{source.title}</span><em>p. {source.page}</em>
      {result?.image && <>
        <Icon title="Zoom out" disabled={zoom <= 1} onClick={() => setZoom(zoom - .5)}><Minus/></Icon>
        <Icon title="Zoom in" disabled={zoom >= 4} onClick={() => setZoom(zoom + .5)}><Plus/></Icon>
      </>}
    </header>
    <div className="paper">
      {result === null ? 'Loading…' : !result ? 'Page unavailable.' :
        result.image ? <Scan zoom={zoom} result={result} title={source.title}/> : result.text}
    </div>
  </div>
}

function Study({state}) {
  const {subject, phase, messages, folder, count, web, effort, error} = state
  const [draft,setDraft] = useState('')
  const [selection,setSelection] = useState(null)
  const submitting = useRef(false)
  const recovery = useRef(0)
  const editor = useRef(null)
  useLayoutEffect(() => {
    if (state.recovery > recovery.current) {
      recovery.current = state.recovery
      if (state.restoreMode === 'edit') setDraft(state.restored)
      else setDraft(text => (state.restoreMode === 'append' ? [text,state.restored] : [state.restored,text]).filter(Boolean).join(' '))
      editor.current.focus()
    }
  }, [state.recovery])
  useLayoutEffect(() => {
    editor.current.style.height = 'auto'
    editor.current.style.height = Math.min(editor.current.scrollHeight, 84) + 'px'
  }, [draft, state.mic])
  const scroll = useRef(null)
  const follow = useRef(true)
  const first = !messages.length
  const busy = ['running','indexing','importing'].includes(phase)
  const mic = !!state.mic
  const locked = busy || mic
  const useSubject = first && !!subject && !draft.trim()
  const steering = phase === 'running' && !first
  const current = messages.at(-1)
  const amended = steering ? [current.question, draft.trim()].filter(Boolean).join('\n') : draft
  const tooLong = new TextEncoder().encode(amended).length >= 32000 || new TextEncoder().encode(draft).length >= 32000
  const blocked = phase === 'blocked'
  const enabled = !blocked && !tooLong && !mic && (steering
    ? !!draft.trim()
    : !busy && (useSubject || !!draft.trim() || state.attachments.length > 0))
  useLayoutEffect(() => {
    if (follow.current) scroll.current.scrollTop = scroll.current.scrollHeight
  }, [state.version])
  useEffect(() => {
    const key = event => {
      if (event.key !== 'Escape' || event.isComposing) return
      event.preventDefault()
      if (mic) send('cancelMic')
      else if (selection) setSelection(null)
      else send(busy ? 'stop' : 'close')
    }
    window.addEventListener('keydown', key)
    return () => window.removeEventListener('keydown', key)
  }, [busy, selection, mic])
  async function submit() {
    if (!enabled || submitting.current) return
    submitting.current = true
    follow.current = true
    try {
      const accepted = steering ? await send('steer', draft, -1, current.id) : await send('send', draft)
      if (accepted) setDraft(text => text === draft ? '' : text)
    } finally { submitting.current = false }
  }
  return <>
    <div className="layout" inert={!!selection}>
      <header><BookOpen className="brand"/><strong>Research</strong>
        <div className="grow"/>
        <em>{effort}</em>
        <Icon title="Close research" onClick={() => send('close')}><X/></Icon>
      </header>
      <main ref={scroll} onScroll={({currentTarget:el}) => {
        follow.current = el.scrollHeight - el.clientHeight - el.scrollTop <= 1
      }}>
        {subject && <div className="context"><FileText/><div>{subject}</div></div>}
        {!!folder && <div className="folder">
          <Folder/><div><span>{folder}</span><small>{phase === 'indexing' ? 'Indexing on this Mac…' : count}</small></div>
          {first && !busy && <Icon title="Remove folder" onClick={() => send('remove')}><X/></Icon>}
        </div>}
        {first && <div className="setup">
          <BookOpen/>
          <h1>{blocked ? 'Choose another folder' : folder ? 'Ask your course' : subject ? 'Check this answer' : 'Explore a question'}</h1>
          <p>{blocked ? 'Remove this folder to continue without course materials.' : folder ? state.provider + ' can read file names, excerpts and pages, and run scripts on extracted text.' :
            'Add a folder to search PDFs and notes on this Mac.'}</p>
          {(!folder || blocked) && <button className="choose" onClick={() => send('folder')}><FolderPlus/>Choose folder</button>}
        </div>}
        {messages.map((message,index) => <Message key={message.id} message={message} locked={locked}
          course={!!folder && !web} index={index} running={phase === 'running' && index === messages.length - 1} onOpen={mic ? () => {} : setSelection}/>)}
        {state.stopped && <div className="prompt">
          <div className="question">{state.stopped}</div>
          <PromptActions locked={locked}/>
        </div>}
      </main>
      {first && !blocked && phase !== 'indexing' && <div className="web">
        <Globe/>{web ? (folder ? 'Web on · Queries may reveal course details' : 'Web on · Bash available') : 'Web off · Bash available'}
      </div>}
      {(error || tooLong) && <div className="error" role="alert">{tooLong ? 'Shorten your question.' : error}</div>}
      {!!state.attachments.length && <div className="attachments">{state.attachments.map((name,i) =>
        <button key={i} disabled={locked} title={'Remove '+name} onClick={() => send('detach','',i)}><span>{name}</span><X/></button>)}</div>}
      <footer>
        {!mic && <Icon title={first && !folder ? "Attach images or documents" : "Attach images"} disabled={busy} onClick={() => send('attach')}><Paperclip/></Icon>}
        {mic && <><span className="record"><Mic/>{state.mic}</span>
          <Icon title="Cancel recording" onClick={() => send('cancelMic')}><X/></Icon>
          <button title="Transcribe" disabled={!state.micReady} onClick={() => send('finishMic')}><Check/></button></>}
        <textarea hidden={mic} ref={editor} rows={1} aria-label="Research question" value={draft} onChange={e => setDraft(e.target.value)}
          onKeyDown={e => {
            if(e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) {
              e.preventDefault()
              submit()
            }
          }} placeholder={steering ? 'Refine this answer…' : first ? subject ? 'Add instructions…' : 'Ask a question…' : 'Ask a follow-up…'}/>
        {!mic && (busy
          ? <Icon title="Stop" onClick={() => send('stop')}><Square fill="currentColor"/></Icon>
          : <Icon title="Dictate a message" onClick={() => send('mic')}><Mic/></Icon>)}
        {!mic && <button className={useSubject ? "start" : ""} aria-label={steering ? "Steer" : "Start research"}
          title={steering ? "Steer" : "Start research"} disabled={!enabled} onClick={submit}>
          {useSubject && 'Start'}<ArrowUp/>
        </button>}
      </footer>
    </div>
    {selection && <Page selection={selection} back={() => setSelection(null)}/>}
  </>
}

const root = createRoot(document.getElementById('course'))
let version = -1
window.updateStudy = state => {
  if (version >= state.version) return
  version = state.version
  root.render(<Study state={state}/>)
}
