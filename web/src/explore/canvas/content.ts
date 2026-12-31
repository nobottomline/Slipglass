// Scripted material for the exploration. Every value here is worked out by hand and consistent across the sheet and ledger.

export type Block =
  | { kind: 'text'; body: string }
  | { kind: 'math'; tex: string; mark?: string }

export interface Answer {
  lead: string
  leadMark?: string
  blocks: Block[]
  copy: string
}

export type Shot = { kind: 'worksheet' } | { kind: 'image'; url: string }

export interface Entry {
  id: number
  question: string
  shots: Shot[]
  origin?: string
  versions: Answer[]
  selected: number
  state: 'working' | 'done' | 'stopped'
  shown: number
}

export interface Row { left: string; right: string }

export interface Note {
  id: number
  mark: string
  question?: string
  title: string
  body: string
  rows: Row[]
  plot?: boolean
  working?: boolean
}

const text = (body: string): Block => ({ kind: 'text', body })
const math = (tex: string, mark?: string): Block => ({ kind: 'math', tex, mark })

const ROOTS = String.raw`x_1 = 3,\quad x_2 = -\tfrac12`

const DISCRIMINANT: Answer = {
  lead: ROOTS,
  leadMark: 'a',
  blocks: [
    text(String.raw`Here \(a=2\), \(b=-5\), \(c=-3\). Start with the discriminant.`),
    math(String.raw`D = (-5)^2 - 4\cdot 2\cdot(-3) = 49`),
    text(String.raw`It is positive, so there are two real roots. Substitute into the quadratic formula.`),
    math(String.raw`x_{1,2} = \frac{5 \pm \sqrt{49}}{4} = \frac{5 \pm 7}{4}`, 'b'),
  ],
  copy: 'x₁ = 3, x₂ = −1/2\n\nD = (−5)² − 4·2·(−3) = 49\nx = (5 ± 7) / 4',
}

const FACTORING: Answer = {
  lead: ROOTS,
  leadMark: 'a',
  blocks: [
    text(String.raw`Split the middle term. The two numbers must multiply to \(-6\) and add to \(-5\), so take \(-6\) and \(1\).`),
    math(String.raw`2x^2 - 6x + x - 3 = 0`),
    text('Group the terms and factor.'),
    math(String.raw`(2x + 1)(x - 3) = 0`, 'b'),
    text(String.raw`A product is zero when one factor is zero, which gives both roots.`),
  ],
  copy: 'x₁ = 3, x₂ = −1/2\n\n2x² − 6x + x − 3 = 0\n(2x + 1)(x − 3) = 0',
}

const SQUARE: Answer = {
  lead: ROOTS,
  leadMark: 'a',
  blocks: [
    text(String.raw`Divide by \(2\) and complete the square.`),
    math(String.raw`\left(x - \tfrac54\right)^2 = \tfrac32 + \tfrac{25}{16} = \tfrac{49}{16}`),
    text('Take the square root of both sides.'),
    math(String.raw`x = \tfrac54 \pm \tfrac74`, 'b'),
  ],
  copy: 'x₁ = 3, x₂ = −1/2\n\n(x − 5/4)² = 49/16\nx = 5/4 ± 7/4',
}

const NEGATIVE: Answer = {
  lead: String.raw`x_2 = \frac{5 - 7}{4} = -\frac12`,
  blocks: [
    text(String.raw`The second root takes the minus sign. Since \(7 > 5\), the numerator falls below zero while the denominator stays positive.`),
    text(String.raw`You can see it earlier, too: \(c/a = -\tfrac32\) is negative, so the roots must have opposite signs.`),
  ],
  copy: 'x₂ = (5 − 7) / 4 = −1/2',
}

const VERTEX: Answer = {
  lead: String.raw`\left(\tfrac54,\; -\tfrac{49}{8}\right)`,
  blocks: [
    text('The vertex lies halfway between the roots.'),
    math(String.raw`x_v = \frac{3 + \left(-\frac12\right)}{2} = \frac54`),
    text('Substitute it back into the expression.'),
    math(String.raw`y_v = 2\cdot\tfrac{25}{16} - \tfrac{25}{4} - 3 = -\tfrac{49}{8}`),
  ],
  copy: 'Vertex (5/4, −49/8)',
}

const CHECK: Answer = {
  lead: String.raw`2x^2 - 5x - 3 = 0 \;\text{ holds for both roots}`,
  blocks: [
    text('Substitute each root back into the equation.'),
    math(String.raw`2\cdot 3^2 - 5\cdot 3 - 3 = 18 - 15 - 3 = 0`),
    math(String.raw`2\cdot\tfrac14 + \tfrac52 - 3 = 0`),
  ],
  copy: '2·9 − 15 − 3 = 0\n2·(1/4) + 5/2 − 3 = 0',
}

const PAIR: Answer = {
  lead: String.raw`x^2 + 5x - 14 = 0`,
  blocks: [
    text(String.raw`An equation with roots \(2\) and \(-7\) has these two factors.`),
    math(String.raw`(x - 2)(x + 7) = 0`),
    text('Expand the product.'),
    math(String.raw`x^2 + 7x - 2x - 14 = 0`),
  ],
  copy: 'x² + 5x − 14 = 0\n\n(x − 2)(x + 7) = 0',
}

export const CAPTURES = [
  { question: 'Solve the equation in problem 4.', answer: DISCRIMINANT },
  { question: 'Now problem 5: roots 2 and −7.', answer: PAIR },
]

export const METHODS = [DISCRIMINANT, FACTORING, SQUARE]
export const CALL_QUESTION = 'What is the vertex of the same parabola?'
export const DICTATED = 'Why is the second root negative?'

export function reply(question: string, first: boolean): { answer: Answer; matched: boolean } {
  if (/negativ|minus|second root|sign/i.test(question)) return { answer: NEGATIVE, matched: true }
  if (/vertex|minimum|lowest|parabola|graph/i.test(question)) return { answer: VERTEX, matched: true }
  if (/check|verify|sure|correct|substitut/i.test(question)) return { answer: CHECK, matched: true }
  if (/root|solve|quadratic|x²|x\^2/i.test(question)) return { answer: DISCRIMINANT, matched: true }
  return { answer: first ? DISCRIMINANT : CHECK, matched: false }
}

export const startEntries = (): Entry[] => [
  {
    id: 1, question: 'Solve the equation in problem 4.', shots: [{ kind: 'worksheet' }], origin: 'Homework 4.pdf',
    versions: [DISCRIMINANT, FACTORING], selected: 0, state: 'done', shown: 99,
  },
  {
    id: 2, question: 'Why is the second root negative?', shots: [],
    versions: [NEGATIVE], selected: 0, state: 'done', shown: 99,
  },
]

export const PLOT = JSON.stringify({
  x: [-2, 4.5], y: [-8, 10], curves: ['2*x^2-5*x-3'], points: [[-0.5, 0], [3, 0], [1.25, -6.125]],
})

export const startNotes = (): Note[] => [
  {
    id: 1, mark: 'a', title: 'Both roots satisfy the equation.',
    body: 'Substituting each one leaves nothing over, and the curve crosses the axis at the same two points.',
    rows: [
      { left: String.raw`2\cdot 3^2 - 5\cdot 3 - 3`, right: '0' },
      { left: String.raw`2\left(-\tfrac12\right)^2 + \tfrac52 - 3`, right: '0' },
    ],
    plot: true,
  },
  {
    id: 2, mark: 'b', title: 'The sum and product agree too.',
    body: String.raw`Your course notes give \(-b/a\) for the sum of the roots and \(c/a\) for their product [1]. Neither uses the quadratic formula.`,
    rows: [
      { left: String.raw`3 + \left(-\tfrac12\right) = -\tfrac{b}{a}`, right: String.raw`\tfrac52` },
      { left: String.raw`3\cdot\left(-\tfrac12\right) = \tfrac{c}{a}`, right: String.raw`-\tfrac32` },
    ],
  },
]

export const ledgerReply = (id: number, question: string): Note => ({
  id, question, mark: String.fromCharCode(96 + Math.min(id, 26)), title: 'The lowest point sits between the roots.',
  body: String.raw`The curve is symmetric about \(x=\tfrac54\), so its minimum is there.`,
  rows: [
    { left: String.raw`\tfrac12\left(3 - \tfrac12\right)`, right: String.raw`\tfrac54` },
    { left: String.raw`2\cdot\tfrac{25}{16} - \tfrac{25}{4} - 3`, right: String.raw`-\tfrac{49}{8}` },
  ],
  working: true,
})

export const STEPS: { text: string; code?: string }[] = [
  { text: 'Searched the Algebra folder for “sum of the roots”' },
  { text: 'Read Quadratic equations.pdf, page 14' },
  { text: 'Substituted the first root', code: '2*3**2 - 5*3 - 3 = 0' },
  { text: 'Substituted the second root', code: '2*0.25 + 2.5 - 3 = 0.0' },
]

export const SOURCE = { title: 'Quadratic equations.pdf', page: 14 }
