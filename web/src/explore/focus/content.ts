import { renderPlot } from '../../lib/plot'

// Inline text uses $tex$, **strong** and [1] for a citation.
export type Block =
  | { p: string; mark?: boolean }
  | { tex: string; mark?: boolean }
  | { plot: string }

export interface Check {
  kind: 'page' | 'run' | 'compare'
  label: string
  detail: string
}

export interface Source {
  title: string
  page: number
  heading: string
  body: Block[]
}

export interface Report {
  verdict: string
  // False when there is nothing to compare Quick with.
  holds: boolean
  checks: Check[]
  blocks: Block[]
  source?: Source
}

export interface Topic {
  versions: Block[][]
  // One line that stands in for the whole answer while its card rests.
  result: string
  report: Report
}

export type Shot =
  | { id: string; kind: 'sheet'; problem: number; formula: string; topic: Topic }
  | { id: string; kind: 'image'; url: string; name: string }

let serial = 0
export const uid = () => `fx${++serial}`

const plot = (spec: object): Block => ({ plot: JSON.stringify(spec) })
const six = (value: number) => value.toFixed(6).replace('-', '−')

const TRIG_NOTES: Source = {
  title: 'Trigonometry notes.pdf',
  page: 14,
  heading: '3.4  Equations with sine and cosine',
  body: [
    { p: 'Equations that mix sine and cosine of the same angle reduce to one function. Check first that the function you divide by is never zero at a solution.' },
    { p: '**Proposition 3.** The equation $\\sin x=\\cos x$ holds exactly when $\\tan x=1$, that is, when', mark: true },
    { tex: 'x=\\frac{\\pi}{4}+k\\pi,\\qquad k\\in\\mathbb{Z}.', mark: true },
    { p: 'Proof. If $\\cos x=0$ then $\\sin x=\\pm1$, so the two sides differ. Dividing by $\\cos x$ is therefore allowed, and tangent has period $\\pi$.' },
    { p: '**Shifts.** A quarter turn exchanges the two functions:' },
    { tex: '\\sin\\!\\left(x+\\tfrac{\\pi}{2}\\right)=\\cos x,\\qquad \\sin\\!\\left(x-\\tfrac{\\pi}{2}\\right)=-\\cos x.' },
    { p: 'Exercise 12. Find every $x$ in $[0,2\\pi]$ with $\\sin x=-\\cos x$.' },
  ],
}

const ALGEBRA_NOTES: Source = {
  title: 'Algebra review.pdf',
  page: 6,
  heading: '1.3  Quadratic equations',
  body: [
    { p: 'Write the equation as $ax^2+bx+c=0$ with $a\\neq0$ before reading off the coefficients.' },
    { p: '**Theorem 2.** When $D=b^2-4ac$ is positive, there are two real roots', mark: true },
    { tex: 'x_{1,2}=\\frac{-b\\pm\\sqrt{D}}{2a}.', mark: true },
    { p: 'Their sum is $-\\frac{b}{a}$ and their product is $\\frac{c}{a}$, which gives a quick check of any pair of roots.' },
    { p: 'A negative product means the roots have opposite signs.' },
  ],
}

export const CROSSINGS: Topic = {
  result: '$x=\\frac{\\pi}{4}+k\\pi$',
  versions: [
    [
      { p: '**The first positive solution** is $x=\\frac{\\pi}{4}$.' },
      { p: 'Where the curves meet, $\\cos x$ can’t be zero, because $\\sin x$ would be $1$ or $-1$. Divide both sides by it:' },
      { tex: '\\sin x=\\cos x\\;\\Rightarrow\\;\\tan x=1' },
      { p: 'Tangent repeats every $\\pi$, so each half turn adds a solution.' },
      { tex: 'x=\\frac{\\pi}{4}+k\\pi,\\quad k\\in\\mathbb{Z}' },
    ],
    [
      { p: 'Move everything to one side and combine it into a single sine:' },
      { tex: '\\sin x-\\cos x=\\sqrt2\\,\\sin\\!\\left(x-\\frac{\\pi}{4}\\right)=0' },
      { p: 'Sine is zero at whole multiples of $\\pi$, so $x-\\frac{\\pi}{4}=k\\pi$.' },
      { tex: 'x=\\frac{\\pi}{4}+k\\pi,\\quad k\\in\\mathbb{Z}' },
    ],
  ],
  report: {
    verdict: 'Quick’s answer holds',
    holds: true,
    checks: [
      { kind: 'page', label: 'Read Trigonometry notes.pdf, page 14', detail: 'Proposition 3 covers this equation' },
      { kind: 'run', label: 'Substituted x = π/4', detail: `sin ${six(Math.sin(Math.PI / 4))}   cos ${six(Math.cos(Math.PI / 4))}` },
      { kind: 'run', label: 'Substituted x = 5π/4', detail: `sin ${six(Math.sin(5 * Math.PI / 4))}   cos ${six(Math.cos(5 * Math.PI / 4))}` },
      { kind: 'compare', label: 'Compared with Quick', detail: 'Same set of solutions' },
    ],
    blocks: [
      { p: 'Your notes give the same result, $x=\\frac{\\pi}{4}+k\\pi$, and allow the division by $\\cos x$ [1].' },
      plot({
        x: [-1, 7], y: [-1.35, 1.35], curves: ['sin(x)', 'cos(x)'],
        points: [[0.785398, 0.707107], [3.926991, -0.707107]],
      }),
      { p: 'One full turn has two crossings, half a turn apart:' },
      { tex: '\\left(\\tfrac{\\pi}{4},\\tfrac{\\sqrt2}{2}\\right)\\quad\\left(\\tfrac{5\\pi}{4},-\\tfrac{\\sqrt2}{2}\\right)' },
    ],
    source: TRIG_NOTES,
  },
}

const SHIFT: Topic = {
  result: 'Left: every $x$. Right: $x=\\frac{\\pi}{2}+k\\pi$',
  versions: [[
    { p: 'It depends on the direction. Shifted **left**, sine becomes cosine:' },
    { tex: '\\sin\\!\\left(x+\\frac{\\pi}{2}\\right)=\\cos x' },
    { p: 'The curves coincide, so every $x$ is an intersection. Shifted **right**, it becomes $-\\cos x$, which meets $\\cos x$ only where both are zero.' },
    { tex: 'x=\\frac{\\pi}{2}+k\\pi,\\quad k\\in\\mathbb{Z}' },
  ]],
  report: {
    verdict: 'Quick’s answer holds',
    holds: true,
    checks: [
      { kind: 'page', label: 'Read Trigonometry notes.pdf, page 14', detail: 'Both shift identities are listed' },
      { kind: 'run', label: 'Shifted right, at x = π/2', detail: `sin ${six(Math.sin(0))}   cos ${six(Math.abs(Math.cos(Math.PI / 2)))}` },
      { kind: 'compare', label: 'Compared with Quick', detail: 'Same in both directions' },
    ],
    blocks: [
      { p: 'The page states both identities [1]. This is the shift to the right:' },
      plot({
        x: [-1, 7], y: [-1.35, 1.35], curves: ['sin(x-pi/2)', 'cos(x)'],
        points: [[1.570796, 0], [4.712389, 0]],
      }),
      { p: 'The curves mirror each other across the axis and meet only on it.' },
    ],
    source: TRIG_NOTES,
  },
}

const quadraticReport: Report = {
  verdict: 'Quick’s answer holds',
  holds: true,
  checks: [
    { kind: 'page', label: 'Read Algebra review.pdf, page 6', detail: 'Theorem 2 and the sum and product check' },
    { kind: 'run', label: 'Substituted both roots', detail: `f(3) = ${2 * 9 - 15 - 3}   f(−0.5) = ${2 * 0.25 + 2.5 - 3}` },
    { kind: 'compare', label: 'Compared with Quick', detail: 'Same two roots' },
  ],
  blocks: [
    { p: 'The product of the roots should be $\\frac{c}{a}=-\\frac32$ [1], and $3\\cdot\\left(-\\frac12\\right)$ gives exactly that.' },
    plot({ x: [-2, 4.5], y: [-8, 8], curves: ['2*x^2-5*x-3'], points: [[3, 0], [-0.5, 0]] }),
  ],
  source: ALGEBRA_NOTES,
}

export const ROOTS: Topic = {
  result: '$x_1=3,\\;x_2=-\\frac12$',
  versions: [
    [
      { p: '**Two roots:** $x_1=3$ and $x_2=-\\frac12$.' },
      { p: 'For $2x^2-5x-3=0$, start with the discriminant.' },
      { tex: 'D=(-5)^2-4\\cdot2\\cdot(-3)=49' },
      { tex: 'x_{1,2}=\\frac{5\\pm\\sqrt{49}}{4}=\\frac{5\\pm7}{4}' },
    ],
    [
      { p: 'Factor the left side:' },
      { tex: '2x^2-5x-3=(2x+1)(x-3)' },
      { p: 'A product is zero when one factor is, so $x_1=3$ and $x_2=-\\frac12$.' },
    ],
  ],
  report: quadraticReport,
}

const NEGATIVE: Topic = {
  result: 'The minus sign gives $-\\frac12$',
  versions: [[
    { p: 'Take the minus sign in the quadratic formula.' },
    { tex: 'x_2=\\frac{5-7}{4}=\\frac{-2}{4}=-\\frac12' },
    { p: 'The square root is larger than $5$, so the numerator drops below zero.' },
  ]],
  report: quadraticReport,
}

const PARTS: Topic = {
  result: '$\\int_0^1 xe^x\\,dx=1$',
  versions: [[
    { p: 'Integrate by parts with $u=x$ and $dv=e^x\\,dx$.' },
    { tex: '\\int_0^1 x\\,e^x\\,dx=\\Big[xe^x-e^x\\Big]_0^1' },
    { p: 'At $1$ the bracket is $0$. At $0$ it is $-1$. The integral is **exactly 1**.' },
  ]],
  report: {
    verdict: 'Quick’s answer holds',
    holds: true,
    checks: [
      { kind: 'run', label: 'Summed 1,000 midpoint strips', detail: midpoint().toFixed(6) },
      { kind: 'compare', label: 'Compared with Quick', detail: 'Agrees to six digits' },
    ],
    blocks: [
      { p: 'A numeric sum gives the same area under $y=xe^x$ between $0$ and $1$.' },
      plot({ x: [-0.4, 1.4], y: [-0.6, 3.4], curves: ['x*exp(x)'], vertical: [1], points: [[0, 0], [1, 2.718282]] }),
    ],
  },
}

function midpoint() {
  let sum = 0
  for (let i = 0; i < 1000; i++) {
    const x = (i + 0.5) / 1000
    sum += x * Math.exp(x) / 1000
  }
  return sum
}

// Says what this build can do instead of inventing an answer.
const PREVIEW: Topic = {
  result: 'Not in this preview',
  versions: [[
    { p: 'This design preview isn’t connected to a model, so it can’t answer that one.' },
    { p: 'Try **What if I shift sine by π/2?** or **Plot x^2 - 2**.' },
  ]],
  report: {
    verdict: 'Nothing to check yet',
    holds: false,
    checks: [],
    blocks: [{ p: 'This design preview isn’t connected to a model. Verify the sine and cosine answer in Quick to see a full report.' }],
  },
}

function plotted(request: string): Topic | null {
  const curves = request.toLowerCase().replace(/[?.!]+$/, '').replace(/−/g, '-').replace(/π/g, 'pi').replace(/²/g, '^2').replace(/³/g, '^3')
    .split(/\s+and\s+|,/).map(item => item.replace(/^\s*(?:y|f\(x\))\s*=\s*/, '').replace(/(?<![a-z\d.])([\d.]+)\s*(?=[a-z(])/g, '$1*').trim()).filter(Boolean)
  const spec = JSON.stringify({ x: [-5, 5], y: [-4, 4], curves })
  if (!curves.length || renderPlot(spec).className === 'plot-error') return null
  const graph: Block = { plot: spec }
  const names = curves.map(item => item.replaceAll('*', '·')).join(', ')
  return {
    result: `Graph of ${names}`,
    versions: [[graph, { p: 'Point at a curve to read coordinates. Drag to move the view.' }]],
    report: {
      verdict: 'Drawn from the expression',
      holds: true,
      checks: [{ kind: 'run', label: 'Sampled the curve', detail: names }],
      blocks: [graph, { p: 'The graph uses local samples, so read exact values from the expression.' }],
    },
  }
}

export function answerFor(question: string, shots: Shot[]): Topic {
  const text = question.toLowerCase()
  const request = question.match(/\b(?:plot|graph|draw|sketch)\s+(.+)/i)
  const graph = request && plotted(request[1])
  if (graph) return graph
  if (/shift|π\s*\/\s*2|pi\s*\/\s*2/.test(text)) return SHIFT
  if (/negative|minus/.test(text)) return NEGATIVE
  if (/sin.*cos|cos.*sin|intersect|cross/.test(text)) return CROSSINGS
  if (/root|quadratic|discriminant/.test(text)) return ROOTS
  const sheet = shots.find(shot => shot.kind === 'sheet')
  return sheet ? sheet.topic : PREVIEW
}

export const worksheet = (): Shot => ({ id: uid(), kind: 'sheet', problem: 6, formula: 'sin x = cos x', topic: CROSSINGS })
export const capturedPage = (): Shot => ({ id: uid(), kind: 'sheet', problem: 4, formula: '2x² − 5x − 3 = 0', topic: ROOTS })
export const pastedPage = (): Shot => ({ id: uid(), kind: 'sheet', problem: 7, formula: '∫₀¹ x eˣ dx', topic: PARTS })

export const SPOKEN = 'And if we shift sine by pi over two, where do they cross then?'
export const DICTATED = 'What if I shift sine by π/2?'

export interface Answer {
  blocks: Block[]
  // How many blocks have arrived. Fewer than all of them, with nothing live, means stopped.
  shown: number
}

export interface Card {
  id: string
  question: string
  shots: Shot[]
  // Length of the call recording this question came from.
  heard?: string
  topic: Topic
  answers: Answer[]
  selected: number
}

export interface Finding {
  id: string
  question: string
  topic: Topic
  shown: number
}

const complete = (blocks: Block[]): Answer => ({ blocks, shown: blocks.length })

export const seedCards = (): Card[] => [
  {
    id: 'seed-roots', question: 'Solve this and show the steps', shots: [capturedPage()], topic: ROOTS,
    answers: ROOTS.versions.map(complete), selected: 0,
  },
  {
    id: 'seed-crossings', question: 'Where do sin\u00a0x and cos\u00a0x intersect?', shots: [worksheet()], topic: CROSSINGS,
    answers: CROSSINGS.versions.map(complete), selected: 0,
  },
]

export const seedFindings = (): Finding[] => [
  { id: 'seed-finding', question: 'Where do sin\u00a0x and cos\u00a0x intersect?', topic: CROSSINGS, shown: CROSSINGS.report.blocks.length },
]

export function plain(blocks: Block[]) {
  return blocks.map(block => 'p' in block ? block.p : 'tex' in block ? `\\[${block.tex}\\]` : '```plot\n' + block.plot + '\n```').join('\n\n')
}
