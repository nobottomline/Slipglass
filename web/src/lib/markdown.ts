import DOMPurify from 'dompurify'
import katex from 'katex'
import { marked, type Token, type TokensList } from 'marked'
import { renderPlot } from './plot'

type Formula = { plot: string } | { tex: string; display: boolean }

interface Tokenized {
  text: string
  formulas: Formula[]
  prefix: string
}

// Reserve complete math spans before Markdown consumes backslashes. Leave code alone.
function tokenize(source: string, final: boolean, prefix: string): Tokenized {
  const formulas: Formula[] = []
  let plots = 0
  const start = /```|`|\\\[|\\\(|\$\$|(?<!\\)\$(?=[^\s$])/g
  let text = ''
  let last = 0
  let match: RegExpExecArray | null
  while ((match = start.exec(source))) {
    const token = match[0]
    const endToken = token === '\\[' ? '\\]' : token === '\\(' ? '\\)' : token
    const end = source.indexOf(endToken, start.lastIndex)
    text += source.slice(last, match.index)
    const plot = token === '```' && /^plot[ \t]*\r?\n/i.test(source.slice(start.lastIndex, start.lastIndex + 32))
    if (plot && end < 0) {
      text += final ? 'Incomplete graph. Ask for a revised plot.' : 'Drawing graph…'
      return { text, formulas, prefix }
    }
    // A dollar followed by another price is not a closing math delimiter.
    if (token === '$' && (end < 0
      ? /^\d/.test(source.slice(start.lastIndex))
      : /\s/.test(source[end - 1]) || /\d/.test(source[end + 1] || ''))) {
      text += '$'
      last = start.lastIndex
      continue
    }
    if (end < 0) {
      if (final || token.startsWith('`')) text += source.slice(match.index)
      return { text, formulas, prefix }
    }
    last = end + endToken.length
    if (plot) {
      text += prefix + formulas.length + 'Z'
      formulas.push({ plot: ++plots <= 6 ? source.slice(start.lastIndex + 4, end).trim() : '' })
    } else if (token.startsWith('`')) text += source.slice(match.index, last)
    else {
      text += prefix + formulas.length + 'Z'
      formulas.push({ tex: source.slice(start.lastIndex, end), display: token === '$$' || token === '\\[' })
    }
    start.lastIndex = last
  }
  return { text: text + source.slice(last), formulas, prefix }
}

const ALLOWED_TAGS = ['a', 'p', 'strong', 'em', 'del', 'blockquote', 'pre', 'code', 'br', 'hr', 'ul', 'ol', 'li',
  'h1', 'h2', 'h3', 'h4', 'table', 'thead', 'tbody', 'th', 'tr', 'td', 'sup', 'sub']

function safeLinks(tree: DocumentFragment) {
  for (const link of tree.querySelectorAll('a')) {
    let url: URL | undefined
    try { url = new URL(link.getAttribute('href') ?? '') } catch { /* not a URL */ }
    if (url?.protocol !== 'https:' || url.username || url.password) {
      link.replaceWith(...link.childNodes)
    } else {
      link.href = url.href
      link.title = url.hostname
      link.rel = 'noreferrer noopener'
    }
  }
}

const plotSources = new WeakMap<Element, string>()

function insertFormulas(tree: DocumentFragment, { formulas, prefix }: Tokenized, spare: Element[]) {
  const walker = document.createTreeWalker(tree, NodeFilter.SHOW_TEXT)
  const nodes: Text[] = []
  while (walker.nextNode()) nodes.push(walker.currentNode as Text)
  const pattern = new RegExp(prefix + '(\\d+)Z', 'g')
  for (const node of nodes) {
    const parts = node.data.split(pattern)
    if (parts.length === 1) continue
    node.replaceWith(...parts.map((part, i) => {
      if (i % 2 === 0) return part
      const formula = formulas[Number(part)]
      if ('plot' in formula) {
        // Keep the zoom and pan of a graph whose source did not change.
        const kept = spare.findIndex(card => plotSources.get(card) === formula.plot)
        if (kept >= 0) return spare.splice(kept, 1)[0]
        const card = renderPlot(formula.plot)
        if (card.classList.contains('plot-card')) plotSources.set(card, formula.plot)
        return card
      }
      const span = document.createElement('span')
      try {
        katex.render(formula.tex, span, {
          displayMode: formula.display, trust: false, throwOnError: true, maxExpand: 500, maxSize: 10,
        })
      } catch {
        span.textContent = formula.tex
        span.className = 'unrendered'
      }
      return span
    }))
  }
}

export interface RenderOptions {
  // Runs on each new block. `salt` must change whenever its output would.
  decorate?: (tree: DocumentFragment) => void
  salt?: string
}

interface Block {
  key: string
  nodes: ChildNode[]
}

interface Rendered {
  prefix: string
  blocks: Block[]
}

const rendered = new WeakMap<Element, Rendered>()
const parse = { ...marked.getDefaults(), breaks: true }

// Streaming appends to the last block almost every time. Finished blocks keep
// their nodes, which preserves text selection, graph state and math layout.
export function renderAnswer(source: string, final: boolean, root: Element, options: RenderOptions = {}) {
  const before = rendered.get(root)
  const prefix = before?.prefix ?? 'SlipglassFormula' + crypto.getRandomValues(new Uint32Array(1))[0] + 'N'
  const result = tokenize(source, final, prefix)
  const pattern = new RegExp(prefix + '(\\d+)Z', 'g')
  const lexed = marked.lexer(result.text, parse)
  const shared = JSON.stringify(lexed.links) + '\0' + (options.salt ?? '')
  const wanted = lexed.filter(token => token.type !== 'space' && token.type !== 'def').map(token => ({
    token,
    key: shared + '\0' + token.type + '\0' +
      token.raw.trimEnd().replace(pattern, (_, n) => JSON.stringify(result.formulas[Number(n)])),
  }))

  const old = before?.blocks ?? []
  // Something else may have emptied or replaced the content of this element.
  const intact = old.every(block => block.nodes.every(node => node.parentNode === root))
  let kept = 0
  if (intact) while (kept < old.length && kept < wanted.length && old[kept].key === wanted[kept].key) kept++
  const blocks = old.slice(0, kept)

  const staying = new Set<ChildNode>(blocks.flatMap(block => block.nodes))
  const spare = [...root.querySelectorAll('.plot-card')]
    .filter(card => ![...staying].some(node => node.contains(card)))

  const fresh = wanted.slice(kept).map(({ token, key }): Block => {
    const html = marked.parser([token] as Token[] as TokensList, parse)
    const tree = DOMPurify.sanitize(html, { RETURN_DOM_FRAGMENT: true, ALLOWED_TAGS, ALLOWED_ATTR: ['href'] })
      ?? document.createDocumentFragment()
    safeLinks(tree)
    insertFormulas(tree, result, spare)
    options.decorate?.(tree)
    // Whitespace between blocks has no visual effect and would defeat the bookkeeping.
    for (const node of [...tree.childNodes]) {
      if (node.nodeType === Node.TEXT_NODE && !(node as Text).data.trim()) node.remove()
    }
    return { key, nodes: [...tree.childNodes] }
  })
  for (const node of [...root.childNodes]) if (!staying.has(node)) node.remove()
  root.append(...fresh.flatMap(block => block.nodes))
  rendered.set(root, { prefix, blocks: [...blocks, ...fresh] })
}

// One line that stands in for a whole answer: text and formulas, no blocks. Formulas
// come out as MathML, which sits in running text without the KaTeX layout around it.
export function summarize(source: string): ({ text: string } | { math: string })[] {
  const prefix = 'SlipglassSummary' + crypto.getRandomValues(new Uint32Array(1))[0] + 'N'
  const { text, formulas } = tokenize(source, true, prefix)
  const plain = text
    .replace(/```[\s\S]*?(```|$)/g, ' ')
    .replace(/^\s*\|?[\s:|-]*---[\s:|-]*$/gm, ' ')
    .replace(/^\s*(#{1,6}|>|[-*+]|\d+[.)])\s+/gm, '')
    .replace(/!?\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/\s*\[D\d+:\d+\]/g, '')
    .replace(/(\*\*|__|~~|`)/g, '')
    .replace(/(?<![\w*])[*_](\S(?:[^*_\n]*\S)?)[*_](?![\w*])/g, '$1')
    .replace(/\s*\|\s*/g, ' ')
    .replace(/\s+/g, ' ').trim()
  const line: ReturnType<typeof summarize> = []
  let room = 200
  for (const [i, part] of plain.split(new RegExp(prefix + '(\\d+)Z')).entries()) {
    if (room <= 0) break
    if (i % 2 === 0) {
      if (part) line.push({ text: part.slice(0, room) })
      room -= part.length
      continue
    }
    const formula = formulas[Number(part)]
    if ('plot' in formula) continue
    room -= 8
    // A matrix or an aligned block does not fit on one line.
    line.push(/\\(begin|\\)/.test(formula.tex) ? { text: '…' } : inlineMath(slashed(formula.tex)))
  }
  return line
}

// A stacked fraction is taller than the line. Write it as a/b, from the inside out.
function slashed(tex: string): string {
  const part = (value: string) => /^(\\?\w+|\\\w+\s?\w)$/.test(value.trim()) ? value : `(${value})`
  const next = tex.replace(/\\[dtc]?frac\s*(?:\{([^{}]*)\}|(\d))\s*(?:\{([^{}]*)\}|(\d))/g,
    (_, a, a1, b, b1) => ` ${part(a ?? a1)}/${part(b ?? b1)} `)
  return next === tex ? tex : slashed(next)
}

function inlineMath(tex: string): { text: string } | { math: string } {
  try {
    const holder = document.createElement('template')
    holder.innerHTML = katex.renderToString(tex, { output: 'mathml', trust: false, throwOnError: true, maxExpand: 500, maxSize: 10 })
    const math = holder.content.querySelector('math')!
    for (const note of math.querySelectorAll('annotation')) note.remove()
    return { math: math.outerHTML }
  } catch { return { text: tex } }
}

// Load all bundled math fonts before the first answer. Tall matrix delimiters
// use a separate family that WebKit otherwise fetches on the first layout.
export function loadMathFonts() {
  window.mathReady = Promise.all([...document.fonts]
    .filter(font => font.family.includes('KaTeX')).map(font => font.load()))
    .then(() => true, () => false)
}

declare global {
  interface Window {
    // Same entry points the renderer checks have always driven.
    showAnswer?: (source: string, final: boolean, root: Element) => void
    renderPlot?: (source: string) => HTMLElement
  }
}

export function exposeRenderer() {
  window.showAnswer = (source, final, root) => renderAnswer(source, final, root)
  window.renderPlot = renderPlot
}
