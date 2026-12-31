// Sample answers for the prototype. `$…$` is inline TeX, `**…**` is bold.
export interface Step { label: string; tex: string }
export interface Citation { page: number }
export interface Trace { text: string; seconds: number }

export interface Version {
  final: string
  steps?: Step[]
  note?: string
  plot?: boolean
  trace?: Trace[]
  citation?: Citation
}

export type DocId = 'problem' | 'integral' | 'rules' | { src: string }
export interface Attachment { label: string; doc: DocId }

export interface Turn {
  id: number
  text: string
  image?: Attachment
  audio?: string
  versions: Version[]
  selected: number
  state: 'done' | 'working' | 'stopped'
}

const FACTORED: Version = {
  final: String.raw`x_1=3,\quad x_2=-\tfrac12`,
  steps: [
    { label: 'Split', tex: String.raw`2x^2-6x+x-3=0` },
    { label: 'Group', tex: String.raw`2x(x-3)+(x-3)=0` },
    { label: 'Factor', tex: String.raw`(x-3)(2x+1)=0` },
  ],
  note: 'A product is zero when either factor is zero, which gives both roots.',
}

const DISCRIMINANT: Version = {
  final: String.raw`x_1=3,\quad x_2=-\tfrac12`,
  steps: [
    { label: 'Discriminant', tex: String.raw`D=(-5)^2-4\cdot2\cdot(-3)=49` },
    { label: 'Formula', tex: String.raw`x=\frac{5\pm\sqrt{49}}{2\cdot2}=\frac{5\pm7}{4}` },
    { label: 'Roots', tex: String.raw`x_1=\frac{12}{4}=3,\quad x_2=\frac{-2}{4}=-\frac12` },
  ],
  note: '49 is a perfect square, so both roots are rational.',
}

const SIGNS: Version = {
  final: String.raw`x_1x_2=-\tfrac32<0`,
  steps: [
    { label: 'Vieta', tex: String.raw`x_1x_2=\frac{c}{a}=\frac{-3}{2}` },
    { label: 'Check', tex: String.raw`3\cdot\left(-\frac12\right)=-\frac32` },
  ],
  note: 'A negative product means the roots have opposite signs. Since $x_1=3$ is positive, $x_2$ has to be negative.',
}

const VERTEX: Version = {
  final: String.raw`\left(\tfrac54,\,-\tfrac{49}{8}\right)`,
  steps: [
    { label: 'Axis', tex: String.raw`x=-\frac{b}{2a}=\frac{5}{4}` },
    { label: 'Value', tex: String.raw`2\cdot\frac{25}{16}-5\cdot\frac54-3=-\frac{49}{8}` },
  ],
  note: 'This is the lowest point of the parabola, halfway between the two roots.',
}

const SUBSTITUTION: Version = {
  final: String.raw`\text{Both roots check out}`,
  steps: [
    { label: 'x = 3', tex: String.raw`2\cdot9-5\cdot3-3=0` },
    { label: 'x = −½', tex: String.raw`2\cdot\frac14+\frac52-3=0` },
  ],
  note: 'Each root was substituted into the original equation.',
}

const INEQUALITY: Version = {
  final: String.raw`x<-\tfrac12\ \text{ or }\ x>3`,
  steps: [
    { label: 'Factor', tex: String.raw`(x-3)(2x+1)>0` },
    { label: 'Between', tex: String.raw`x=0:\quad(-3)(1)<0` },
  ],
  note: 'The expression is negative between the roots and positive outside them.',
}

export const FROM_CAPTURE: Version = {
  final: String.raw`\int_0^1 x\,e^x\,dx=1`,
  steps: [
    { label: 'By parts', tex: String.raw`u=x,\quad dv=e^x\,dx` },
    { label: 'Integrate', tex: String.raw`\Big[x\,e^x-e^x\Big]_0^1` },
    { label: 'Evaluate', tex: String.raw`(e-e)-(0-1)=1` },
  ],
}

export const FROM_CALL: Version = {
  final: String.raw`\text{No real roots}`,
  steps: [
    { label: 'Discriminant', tex: String.raw`D=(-5)^2-4\cdot2\cdot4` },
    { label: 'Sign', tex: String.raw`25-32=-7<0` },
  ],
  note: 'A negative discriminant means the parabola never reaches the x-axis.',
}

const VERIFIED: Version = {
  final: String.raw`K(3)=0,\quad K\!\left(-\tfrac12\right)=0`,
  note: 'Both roots are zero entries under the revised rule. It asks for **exact fractions**, so write $-\\tfrac12$ rather than $-0.5$.',
  plot: true,
  trace: [
    { text: 'Read Scoring rules.pdf, page 2', seconds: 0.5 },
    { text: 'Evaluated K(3) and K(−1/2)', seconds: 0.3 },
  ],
  citation: { page: 2 },
}

const REPLACED: Version = {
  final: String.raw`K(x)=2x^2-5x-3`,
  note: 'Page 2 defines this rule and says it replaces the table on page 1. The older table rounds every score, so its values can differ.',
  trace: [
    { text: 'Read Scoring rules.pdf, page 1', seconds: 0.4 },
    { text: 'Read Scoring rules.pdf, page 2', seconds: 0.3 },
  ],
  citation: { page: 1 },
}

const LOWEST: Version = {
  final: String.raw`K_{\min}=-\tfrac{49}{8}`,
  steps: [{ label: 'Vertex', tex: String.raw`K\!\left(\frac54\right)=-\frac{49}{8}` }],
  note: 'The rule sets no lower limit, so a negative score is recorded as it is.',
  trace: [
    { text: 'Read Scoring rules.pdf, page 2', seconds: 0.4 },
    { text: 'Evaluated K(5/4)', seconds: 0.2 },
  ],
  citation: { page: 2 },
}

const PROBLEM: Attachment = { label: 'Problem 4', doc: 'problem' }
export const CAPTURED: Attachment = { label: 'Problem 7', doc: 'integral' }
export const PASTED: Attachment = { label: 'Problem 4', doc: 'problem' }

export const quickThread = (): Turn[] => [
  { id: 1, text: 'Find both roots', image: PROBLEM, versions: [FACTORED, DISCRIMINANT], selected: 1, state: 'done' },
  { id: 2, text: 'Why is the second root negative?', versions: [SIGNS], selected: 0, state: 'done' },
]

export const researchThread = (): Turn[] => [
  { id: 3, text: 'Check the roots against the course rules and plot K(x)', versions: [VERIFIED], selected: 0, state: 'done' },
]

const ROTATION = [VERTEX, SUBSTITUTION, INEQUALITY]

export function quickReply(turn: Turn): Version {
  const text = turn.text.toLowerCase()
  if (turn.audio) return FROM_CALL
  if (turn.image?.doc === 'integral') return FROM_CAPTURE
  if (/negative|sign/.test(text)) return SIGNS
  if (/vertex|lowest|minimum/.test(text)) return VERTEX
  if (/check|verify|substitut/.test(text)) return SUBSTITUTION
  if (/>|<|inequal|positive/.test(text)) return INEQUALITY
  if (/factor/.test(text)) return FACTORED
  if (turn.image || /root|solve|discriminant/.test(text)) return DISCRIMINANT
  return ROTATION[turn.id % ROTATION.length]
}

export function researchReply(turn: Turn): Version {
  const text = turn.text.toLowerCase()
  if (/plot|graph|root|check|verify/.test(text)) return VERIFIED
  if (/lowest|minimum|negative|below/.test(text)) return LOWEST
  return REPLACED
}

const plain = (text: string) => text.replaceAll('**', '')
export const versionText = (version: Version) =>
  [version.final, ...(version.steps ?? []).map(step => `${step.label}: ${step.tex}`), version.note && plain(version.note)]
    .filter(Boolean).join('\n')
