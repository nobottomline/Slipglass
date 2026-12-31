import type { Shot } from './content'
import { Tex } from './math'

/** Stand-in capture of a homework page. Drawn here, so no real document ships. */
function Worksheet({ label }: { label?: string }) {
  return <svg viewBox="0 0 360 190" className="cv-shot-art" role={label ? 'img' : undefined} aria-label={label} aria-hidden={!label}>
    <rect width="360" height="190" fill="#fdfcfa" />
    <g fill="#23221f" fontFamily="'Times New Roman', Times, serif">
      <text x="28" y="38" fontSize="15" fontWeight="700">Homework 4</text>
      <text x="332" y="38" fontSize="11" textAnchor="end" fill="#6d6a63">Quadratic equations</text>
      <text x="28" y="76" fontSize="14">4.</text>
      <text x="50" y="76" fontSize="14">Solve the equation. Show every step.</text>
      <text x="74" y="110" fontSize="22" fontStyle="italic">2x² − 5x − 3 = 0</text>
      <text x="28" y="150" fontSize="14">5.</text>
      <text x="50" y="150" fontSize="14">Write an equation whose roots are 2 and −7.</text>
    </g>
    <path d="M28 49.5h304" stroke="#23221f" strokeWidth="0.75" />
    <path d="M50 174.5h282" stroke="#cbc7bd" strokeWidth="0.75" />
  </svg>
}

export function ShotArt({ shot, label }: { shot: Shot; label?: string }) {
  return shot.kind === 'worksheet' ? <Worksheet label={label} /> : <img src={shot.url} alt={label ?? ''} className="cv-shot-art" />
}

export function ScanPage() {
  return <article className="cv-scan" aria-label="Scan of page 14">
    <header><span>Chapter 3</span><span>14</span></header>
    <h4>Sum and product of the roots</h4>
    <p>Let <Tex tex="x_1" /> and <Tex tex="x_2" /> be the roots of <Tex tex="ax^2+bx+c=0" />, where <Tex tex="a\neq 0" />.</p>
    <div className="cv-scan-mark">
      <Tex display tex={String.raw`x_1+x_2=-\frac{b}{a},\qquad x_1x_2=\frac{c}{a}`} />
    </div>
    <p>To prove it, expand <Tex tex="a(x-x_1)(x-x_2)" /> and compare the coefficients with the original equation.</p>
    <p>The two identities give a quick check of any solution. They also show the signs of the roots before the equation is solved: when <Tex tex="c/a<0" />, the signs differ.</p>
  </article>
}

export function TextPage() {
  return <article className="cv-extract" aria-label="Extracted text of page 14">
    <p>Sum and product of the roots</p>
    <p>Let x₁ and x₂ be the roots of ax² + bx + c = 0, where a ≠ 0.</p>
    <p><mark>x₁ + x₂ = −b/a, x₁x₂ = c/a</mark></p>
    <p>To prove it, expand a(x − x₁)(x − x₂) and compare the coefficients with the original equation.</p>
    <p>The two identities give a quick check of any solution. They also show the signs of the roots before the equation is solved: when c/a &lt; 0, the signs differ.</p>
  </article>
}
