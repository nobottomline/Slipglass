// Model text is data, never a script or SVG fragment. A bounded arithmetic
// grammar turns it into functions and every node below is created here.

type Pair = [number, number]
type PlotPoint = [number, number] | [number, number, 'open' | 'closed']
type Fn = ((x: number) => number) & { ratio?: Pair }

interface PlotSpec {
  x: Pair
  y: Pair
  curves: string[]
  vertical?: number[]
  horizontal?: number[]
  points?: PlotPoint[]
}

interface Probe {
  text: string
  series: number
}

interface Graph {
  svg: SVGSVGElement
  probe: (event: PointerEvent) => Probe | null
  hide: () => void
  locate: (event: PointerEvent) => Pair
}

const functions = new Map<string, (x: number) => number>([
  ['sqrt', Math.sqrt], ['cbrt', Math.cbrt], ['abs', Math.abs], ['exp', Math.exp],
  ['log10', Math.log10], ['sin', Math.sin], ['cos', Math.cos], ['tan', Math.tan],
  ['asin', Math.asin], ['acos', Math.acos], ['atan', Math.atan],
  ['sinh', Math.sinh], ['cosh', Math.cosh], ['tanh', Math.tanh],
  ['ln', Math.log], ['log', Math.log],
])

function check(condition: unknown): asserts condition {
  if (!condition) throw new Error('Invalid plot')
}

// Preserve exact integer fractions. Approximating a decimal exponent with
// a nearby fraction could invent a real branch for an undefined power.
function ratio(fn: Fn, n: number, d: number): Fn {
  if (Number.isSafeInteger(n) && Number.isSafeInteger(d) && d) {
    let a = Math.abs(n)
    let b = Math.abs(d)
    while (b) [a, b] = [b, a % b]
    fn.ratio = [(n / a) * Math.sign(d), Math.abs(d) / a]
  }
  return fn
}

// Small arithmetic grammar. Powers associate right and bind more tightly than negation.
function compile(source: unknown): Fn {
  check(typeof source === 'string' && source.length <= 240)
  const tokens = source.toLowerCase().match(/(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?|[a-z]+\d*|\S/g)
  check(tokens && tokens.length <= 128)
  let pos = 0
  function expression(min = 0): Fn {
    const token = tokens![pos++]
    let left: Fn
    if (token === 'x') left = x => x
    else if (token === '-' || token === '+') {
      const operand = expression(3)
      left = token === '-' ? x => -operand(x) : operand
      if (token === '-' && operand.ratio) ratio(left, -operand.ratio[0], operand.ratio[1])
    } else if (token === '(' || functions.has(token)) {
      const fn = functions.get(token)
      if (fn) check(tokens![pos++] === '(')
      const inner = expression()
      check(tokens![pos++] === ')')
      left = fn ? x => fn(inner(x)) : inner
    } else {
      const value = token === 'pi' ? Math.PI : token === 'e' ? Math.E : Number(token)
      check(Number.isFinite(value))
      left = ratio(() => value, value, 1)
    }
    while (pos < tokens!.length) {
      const op = tokens![pos]
      if (op === ')') break
      check('+-*/^'.includes(op) && op.length === 1)
      const precedence = op === '^' ? 3 : '*/'.includes(op) ? 2 : 1
      if (precedence < min) break
      pos++
      const a = left
      const b = expression(op === '^' ? precedence : precedence + 1)
      switch (op) {
        case '+': left = x => a(x) + b(x); break
        case '-': left = x => a(x) - b(x); break
        case '*': left = x => a(x) * b(x); break
        case '/':
          left = x => a(x) / b(x)
          if (a.ratio && b.ratio) ratio(left, a.ratio[0] * b.ratio[1], a.ratio[1] * b.ratio[0])
          break
        case '^':
          if (b.ratio && b.ratio[1] % 2 === 1) {
            const [n, d] = b.ratio
            left = x => {
              const base = a(x)
              const magnitude = Math.abs(base) ** (n / d)
              return base < 0 && n % 2 ? -magnitude : magnitude
            }
          } else left = x => a(x) ** b(x)
          break
      }
    }
    return left
  }
  const fn = expression()
  check(pos === tokens.length)
  return fn
}

const finite = (n: unknown): n is number => Number.isFinite(n) && Math.abs(n as number) <= 1e6
const isRange = (pair: unknown): pair is Pair =>
  Array.isArray(pair) && pair.length === 2 && pair.every(finite) && pair[1] - pair[0] >= 1e-5

const format = (n: number) => String(+n.toPrecision(15)).replaceAll('-', '−')

function ticks([lo, hi]: Pair, count: number) {
  const raw = (hi - lo) / count
  const unit = 10 ** Math.floor(Math.log10(raw))
  const step = unit * [1, 2, 2.5, 5, 10].find(k => k * unit >= raw)!
  const values: number[] = []
  for (let i = Math.ceil(lo / step); i <= Math.floor(hi / step) && values.length < 16; i++) values.push(i * step)
  return values
}

const SVG = 'http://www.w3.org/2000/svg'

// `host` is the SVG on screen when a redraw only supplies new children for it.
function draw(spec: PlotSpec, host?: SVGSVGElement): Graph {
  const { x, y, curves, vertical = [], horizontal = [], points = [] } = spec
  check(isRange(x) && isRange(y) && Array.isArray(curves) && curves.length && curves.length <= 4)
  for (const lines of [vertical, horizontal]) check(Array.isArray(lines) && lines.length <= 12 && lines.every(finite))
  check(Array.isArray(points) && points.length <= 40 && points.every(p =>
    Array.isArray(p) && finite(p[0]) && finite(p[1]) &&
    (p.length === 2 || (p.length === 3 && ['open', 'closed'].includes(p[2])))))
  const fns = curves.map(compile)
  const [xmin, xmax] = x
  const [ymin, ymax] = y
  const xTicks = ticks(x, 8)
  const yTicks = ticks(y, 7)
  const left = Math.max(43, ...yTicks.map(v => format(v).length * 8 + 14))
  const right = 373
  const top = 18
  const bottom = 276
  const X = (v: number) => left + ((v - xmin) / (xmax - xmin)) * (right - left)
  const Y = (v: number) => bottom - ((v - ymin) / (ymax - ymin)) * (bottom - top)
  const withinX = (v: number) => v >= xmin && v <= xmax
  const withinY = (v: number) => v >= ymin && v <= ymax
  const svg = document.createElementNS(SVG, 'svg')
  svg.setAttribute('class', 'function-plot')
  svg.setAttribute('viewBox', '0 0 398 308')
  svg.setAttribute('role', 'img')
  svg.setAttribute('aria-label', curves.map(c => 'y = ' + c).join(', '))

  function add(name: string, attrs: Record<string, string | number>, value?: string) {
    const el = document.createElementNS(SVG, name)
    for (const [key, val] of Object.entries(attrs)) el.setAttribute(key, String(val))
    if (value != null) el.textContent = value
    svg.append(el)
    return el
  }
  const line = (x1: number, y1: number, x2: number, y2: number, style: string) =>
    add('line', { x1, y1, x2, y2, class: style })
  const label = (px: number, py: number, value: string, anchor = 'middle') =>
    add('text', { x: px, y: py, 'text-anchor': anchor }, value)

  let last = -Infinity
  for (const t of xTicks) {
    line(X(t), top, X(t), bottom, 'grid')
    const value = format(t)
    const half = value.length * 4.2
    const center = Math.min(394 - half, Math.max(X(t), half + 4))
    if (center - half - last >= 9) {
      label(center, bottom + 21, value)
      last = center + half
    }
  }
  for (const t of yTicks) {
    line(left, Y(t), right, Y(t), 'grid')
    label(left - 8, Y(t) + 5, format(t), 'end')
  }
  if (withinY(0)) {
    const ay = Y(0)
    line(left, ay, right, ay, 'axis')
    add('path', { d: `M367 ${ay - 3}l6 3-6 3`, class: 'axis' })
    label(385, ay + 4, 'x')
  }
  if (withinX(0)) {
    const ax = X(0)
    line(ax, top, ax, bottom, 'axis')
    add('path', { d: `M${ax - 3} 24l3-6 3 6`, class: 'axis' })
    label(ax, 13, 'y')
  }
  for (const t of vertical.filter(withinX)) line(X(t), top, X(t), bottom, 'guide')
  for (const t of horizontal.filter(withinY)) line(left, Y(t), right, Y(t), 'guide')

  fns.forEach((fn, index) => {
    let path = ''
    let previous: Pair | null = null
    let pen = false
    const xy = (a: number, b: number) => X(a).toFixed(2) + ' ' + Y(b).toFixed(2)
    for (let i = 0; i <= 800; i++) {
      const a = xmin + (xmax - xmin) * (i / 800)
      const b = fn(a)
      const prev: Pair | null = previous
      previous = Number.isFinite(b) ? [a, b] : null
      if (!prev || !previous || vertical.some(v => prev[0] <= v && v <= a)) {
        pen = false
        continue
      }
      const [u, v] = prev
      // Never bridge a pole. Clip steep continuous segments to the viewport.
      if ((v < ymin && b < ymin) || (v > ymax && b > ymax) ||
          (Math.abs(v - b) > (ymax - ymin) / 5 &&
            !(Math.abs(fn((u + a) / 2) - (v + b) / 2) < (ymax - ymin) / 40))) {
        pen = false
        continue
      }
      const clip = (px: number, py: number) => {
        if (withinY(py)) return xy(px, py)
        const edge = py < ymin ? ymin : ymax
        return xy(u + (a - u) * ((edge - v) / (b - v)), edge)
      }
      if (!pen) path += 'M' + clip(u, v)
      path += 'L' + clip(a, b)
      pen = withinY(b)
    }
    if (!host) check(path.length)
    add('path', { d: path, class: 'curve series-' + index })
  })
  for (const [a, b, type] of points) {
    if (withinX(a) && withinY(b)) add('circle', { cx: X(a), cy: Y(b), r: 4.4, class: type === 'open' ? 'open' : 'closed' })
  }

  const crossX = line(0, top, 0, bottom, 'cross')
  const crossY = line(left, 0, right, 0, 'cross')
  const dot = add('circle', { r: 4.5, class: 'probe' })
  const hide = () => { for (const node of [crossX, crossY, dot]) node.setAttribute('visibility', 'hidden') }
  hide()
  function locate(event: PointerEvent): Pair {
    const p = new DOMPoint(event.clientX, event.clientY)
      .matrixTransform((host ?? svg).getScreenCTM()!.inverse())
    return [(p.x - left) / (right - left), (bottom - p.y) / (bottom - top)]
  }
  function probe(event: PointerEvent): Probe | null {
    hide()
    const [u, v] = locate(event)
    if (u < 0 || u > 1 || v < 0 || v > 1) return null
    const a = xmin + u * (xmax - xmin)
    if (vertical.includes(a) || points.some(p => p[2] === 'open' && p[0] === a)) return null
    let distance = Infinity
    let b: number | undefined
    let index = 0
    fns.forEach((fn, i) => {
      const value = fn(a)
      const delta = Math.abs((value - ymin) / (ymax - ymin) - v)
      if (withinY(value) && delta < distance) { b = value; index = i; distance = delta }
    })
    if (b === undefined) return null
    for (const node of [crossX, crossY, dot]) node.removeAttribute('visibility')
    for (const key of ['x1', 'x2']) crossX.setAttribute(key, String(X(a)))
    for (const key of ['y1', 'y2']) crossY.setAttribute(key, String(Y(b)))
    dot.setAttribute('cx', String(X(a)))
    dot.setAttribute('cy', String(Y(b)))
    dot.setAttribute('class', 'probe series-' + index)
    const short = (n: number, span: number) => {
      const digits = Math.max(0, Math.ceil(Math.log10(1000 / span)))
      return format(Number(n.toFixed(Math.max(3, digits))))
    }
    return { text: 'x ' + short(a, xmax - xmin) + '   y ' + short(b, ymax - ymin), series: index }
  }
  return { svg, probe, hide, locate }
}

function interactive(spec: PlotSpec) {
  const root = document.createElement('span')
  root.className = 'plot-card'
  root.dataset.testid = 'plot'
  const bar = document.createElement('span')
  bar.className = 'plot-bar'
  const readout = document.createElement('span')
  readout.className = 'plot-readout'
  bar.append(readout)

  let current = spec
  let graph = draw(spec)
  // The visible SVG stays put. Swapping it mid-drag would drop the pointer capture.
  const svg = graph.svg

  function legend() {
    readout.classList.remove('coordinates')
    readout.replaceChildren(...spec.curves.map((curve, index) => {
      const item = document.createElement('span')
      item.className = 'plot-key series-' + index
      item.textContent = 'y = ' + curve.replaceAll('*', '·')
      return item
    }))
  }
  function coordinates({ text, series }: Probe) {
    readout.classList.add('coordinates')
    const item = document.createElement('span')
    item.className = 'plot-key series-' + series
    item.textContent = text
    readout.replaceChildren(item)
  }
  function button(path: string, text: string, label: string, action: () => void, kind?: string) {
    const el = document.createElement('button')
    el.type = 'button'
    el.setAttribute('aria-label', label)
    if (kind) el.dataset.action = kind
    if (path) {
      const icon = document.createElementNS(SVG, 'svg')
      icon.setAttribute('viewBox', '0 0 24 24')
      icon.setAttribute('aria-hidden', 'true')
      icon.setAttribute('class', 'plot-icon')
      const stroke = document.createElementNS(SVG, 'path')
      stroke.setAttribute('d', path)
      icon.append(stroke)
      el.append(icon)
    } else el.textContent = text
    el.onclick = action
    bar.append(el)
    return el
  }
  const out = button('M5 12h14', '', 'Zoom out', () => adjust(2))
  const reset = button('', 'Reset', 'Reset view', () => replace(spec), 'reset')
  const inside = button('M5 12h14M12 5v14', '', 'Zoom in', () => adjust(0.5))
  root.append(svg, bar)

  function transform(from: PlotSpec, scale: number, dx = 0, dy = 0): PlotSpec | null {
    const axis = ([a, b]: Pair, delta: number): Pair => {
      const mid = (a + b) / 2 + delta * (b - a)
      const radius = (scale * (b - a)) / 2
      return [mid - radius, mid + radius]
    }
    const x = axis(from.x, dx)
    const y = axis(from.y, dy)
    return isRange(x) && isRange(y) ? { ...spec, x, y } : null
  }
  function adjust(scale: number) {
    const next = transform(current, scale)
    if (next) replace(next)
  }
  function replace(next: PlotSpec) {
    graph = draw(next, svg)
    svg.replaceChildren(...graph.svg.childNodes)
    current = next
    refresh()
  }
  function refresh() {
    graph.hide()
    legend()
    reset.disabled = current === spec
    out.disabled = !transform(current, 2)
    inside.disabled = !transform(current, 0.5)
  }

  let drag: { from: PlotSpec; at: Pair; locate: Graph['locate']; moved: boolean } | null = null
  let frame = 0
  function pan(event: PointerEvent) {
    if (!drag) return
    const [u, v] = drag.locate(event)
    const dx = drag.at[0] - u
    const dy = drag.at[1] - v
    if (!drag.moved && Math.hypot(dx, dy) <= 0.01) return
    drag.moved = true
    const next = transform(drag.from, 1, dx, dy)
    if (next) replace(next)
  }
  svg.addEventListener('pointermove', event => {
    if (drag) {
      cancelAnimationFrame(frame)
      frame = requestAnimationFrame(() => pan(event))
      return
    }
    const value = graph.probe(event)
    if (value) coordinates(value)
    else legend()
  })
  svg.addEventListener('pointerleave', () => { if (!drag) { graph.hide(); legend() } })
  svg.addEventListener('pointerdown', event => {
    if (event.button !== 0 || !event.isPrimary) return
    svg.setPointerCapture(event.pointerId)
    graph.hide()
    legend()
    // The plot area shifts with its tick labels, so the whole drag is measured
    // against the geometry it started on.
    drag = { from: current, at: graph.locate(event), locate: graph.locate, moved: false }
  })
  const finish = () => {
    cancelAnimationFrame(frame)
    drag = null
  }
  svg.addEventListener('pointerup', event => {
    pan(event)
    finish()
  })
  svg.addEventListener('pointercancel', () => {
    const origin = drag?.moved ? drag.from : null
    finish()
    if (origin) replace(origin)
  })
  svg.addEventListener('lostpointercapture', finish)
  refresh()
  return root
}

export function renderPlot(source: string): HTMLSpanElement {
  try {
    check(source.length <= 4096)
    return interactive(JSON.parse(source))
  } catch {
    const notice = document.createElement('span')
    notice.className = 'plot-error'
    notice.textContent = 'Could not draw this graph. Ask for a revised plot.'
    return notice
  }
}
