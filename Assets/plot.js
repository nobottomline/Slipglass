// Shared by both WebViews. Model text is data, never a script or SVG fragment.
(() => {
  const functions = new Map(
    ['sqrt','cbrt','abs','exp','log10','sin','cos','tan','asin','acos','atan','sinh','cosh','tanh']
      .map(name => [name, Math[name]]));
  functions.set('ln', Math.log);
  functions.set('log', Math.log);
  const require = condition => { if (!condition) throw new Error('Invalid plot'); };

  // Preserve exact integer fractions. Approximating a decimal exponent with
  // a nearby fraction could invent a real branch for an undefined power.
  function ratio(fn, n, d) {
    if (Number.isSafeInteger(n) && Number.isSafeInteger(d) && d) {
      let a = Math.abs(n), b = Math.abs(d);
      while (b) [a,b] = [b,a%b];
      fn.ratio = [n / a * Math.sign(d), Math.abs(d) / a];
    }
    return fn;
  }

  // Small arithmetic grammar. Powers associate right and bind more tightly than negation.
  function compile(source) {
    require(typeof source === 'string' && source.length <= 240);
    const tokens = source.toLowerCase().match(/(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?|[a-z]+\d*|\S/g);
    require(tokens && tokens.length <= 128);
    let pos = 0;
    function expression(min = 0) {
      const token = tokens[pos++];
      let left;
      if (token === 'x') left = x => x;
      else if (token === '-' || token === '+') {
        const operand = expression(3);
        left = token === '-' ? x => -operand(x) : operand;
        if (token === '-' && operand.ratio) ratio(left,-operand.ratio[0],operand.ratio[1]);
      } else if (token === '(' || functions.has(token)) {
        const fn = functions.get(token);
        if (fn) require(tokens[pos++] === '(');
        const inner = expression();
        require(tokens[pos++] === ')');
        left = fn ? x => fn(inner(x)) : inner;
      } else {
        const value = token === 'pi' ? Math.PI : token === 'e' ? Math.E : Number(token);
        require(Number.isFinite(value));
        left = ratio(() => value,value,1);
      }
      while (pos < tokens.length) {
        const op = tokens[pos];
        if (op === ')') break;
        require('+-*/^'.includes(op) && op.length === 1);
        const precedence = op === '^' ? 3 : '*/'.includes(op) ? 2 : 1;
        if (precedence < min) break;
        pos++;
        const a = left, b = expression(op === '^' ? precedence : precedence + 1);
        switch (op) {
          case '+': left = x => a(x) + b(x); break;
          case '-': left = x => a(x) - b(x); break;
          case '*': left = x => a(x) * b(x); break;
          case '/':
            left = x => a(x) / b(x);
            if (a.ratio && b.ratio)
              ratio(left,a.ratio[0]*b.ratio[1],a.ratio[1]*b.ratio[0]);
            break;
          case '^':
            if (b.ratio && b.ratio[1] % 2 === 1) {
              const [n,d] = b.ratio;
              left = x => {
                const base = a(x);
                const magnitude = Math.abs(base) ** (n/d);
                return base < 0 && n % 2 ? -magnitude : magnitude;
              };
            } else left = x => a(x) ** b(x);
            break;
        }
      }
      return left;
    }
    const fn = expression();
    require(pos === tokens.length);
    return fn;
  }

  const finite = n => Number.isFinite(n) && Math.abs(n) <= 1e6;
  const range = pair => Array.isArray(pair) && pair.length === 2 &&
    pair.every(finite) && pair[1] - pair[0] >= 1e-5;
  function format(n) {
    return String(+n.toPrecision(15)).replaceAll('-', '−');
  }
  function ticks(lo, hi, count) {
    const raw = (hi - lo) / count;
    const unit = 10 ** Math.floor(Math.log10(raw));
    const step = unit * [1, 2, 2.5, 5, 10].find(k => k * unit >= raw);
    const values = [];
    for (let i = Math.ceil(lo / step); i <= Math.floor(hi / step) && values.length < 16; i++)
      values.push(i * step);
    return values;
  }

  function draw(spec, initial = true) {
    const {x, y, curves, vertical = [], horizontal = [], points = []} = spec;
    require(range(x) && range(y) && Array.isArray(curves) && curves.length && curves.length <= 4);
    for (const lines of [vertical, horizontal])
      require(Array.isArray(lines) && lines.length <= 12 && lines.every(finite));
    require(Array.isArray(points) && points.length <= 40 && points.every(p =>
      Array.isArray(p) && finite(p[0]) && finite(p[1]) &&
      (p.length === 2 || p.length === 3 && ['open','closed'].includes(p[2]))));
    const fns = curves.map(compile);
    const [xmin, xmax] = x, [ymin, ymax] = y;
    const xTicks = ticks(xmin, xmax, 8), yTicks = ticks(ymin, ymax, 7);
    const left = Math.max(43, ...yTicks.map(v => format(v).length * 8 + 14));
    const right = 373, top = 18, bottom = 276;
    const X = v => left + (v - xmin) / (xmax - xmin) * (right - left);
    const Y = v => bottom - (v - ymin) / (ymax - ymin) * (bottom - top);
    const withinX = v => v >= xmin && v <= xmax;
    const withinY = v => v >= ymin && v <= ymax;
    const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    svg.setAttribute('class', 'function-plot');
    svg.setAttribute('viewBox', '0 0 398 308');
    svg.setAttribute('role', 'img');
    svg.setAttribute('aria-label', curves.map(c => 'y = ' + c).join(', '));
    function add(name, attrs, value) {
      const el = document.createElementNS(svg.namespaceURI, name);
      for (const [key, val] of Object.entries(attrs)) el.setAttribute(key, val);
      if (value != null) el.textContent = value;
      svg.append(el);
      return el;
    }
    const line = (x1,y1,x2,y2,style) => add('line', {x1,y1,x2,y2,class:style});
    const label = (x,y,value,anchor='middle') =>
      add('text', {x,y,'text-anchor':anchor}, value);
    let last = -Infinity;
    for (const t of xTicks) {
      line(X(t),top,X(t),bottom,'grid');
      const value = format(t);
      const half = value.length * 4.2;
      const center = Math.min(394-half, Math.max(X(t),half+4));
      if (center - half - last >= 9) {
        label(center, bottom + 21, value);
        last = center + half;
      }
    }
    for (const t of yTicks) {
      line(left,Y(t),right,Y(t),'grid');
      label(left-8, Y(t)+5, format(t), 'end');
    }
    if (withinY(0)) {
      const ay = Y(0);
      line(left,ay,right,ay,'axis');
      add('path',{d:'M367 '+(ay-3)+'l6 3-6 3',class:'axis'});
      label(385,ay+4,'x');
    }
    if (withinX(0)) {
      const ax = X(0);
      line(ax,top,ax,bottom,'axis');
      add('path',{d:'M'+(ax-3)+' 24l3-6 3 6',class:'axis'});
      label(ax,13,'y');
    }
    for (const t of vertical.filter(withinX)) line(X(t),top,X(t),bottom,'guide');
    for (const t of horizontal.filter(withinY)) line(left,Y(t),right,Y(t),'guide');

    fns.forEach((fn,index) => {
      let path = '', previous = null, pen = false;
      const xy = (a,b) => X(a).toFixed(2)+' '+Y(b).toFixed(2);
      for (let i=0; i<=800; i++) {
        const a = xmin + (xmax - xmin) * (i/800), b = fn(a);
        const prev = previous;
        previous = Number.isFinite(b) ? [a,b] : null;
        if (!prev || !previous || vertical.some(v => prev[0] <= v && v <= a)) {
          pen = false;
          continue;
        }
        const [u,v] = prev;
        // Never bridge a pole. Clip steep continuous segments to the viewport.
        if ((v < ymin && b < ymin) || (v > ymax && b > ymax) ||
            (Math.abs(v-b) > (ymax-ymin)/5 &&
              !(Math.abs(fn((u+a)/2) - (v+b)/2) < (ymax-ymin)/40))) {
          pen = false;
          continue;
        }
        const clip = (x,y) => {
          if (withinY(y)) return xy(x,y);
          const edge = y < ymin ? ymin : ymax;
          return xy(u + (a-u)*((edge-v)/(b-v)),edge);
        };
        if (!pen) path += 'M'+clip(u,v);
        path += 'L'+clip(a,b);
        pen = withinY(b);
      }
      if (initial) require(path.length);
      add('path',{d:path,class:'curve series-'+index});
    });
    for (const [a,b,type] of points) {
      if (withinX(a) && withinY(b))
        add('circle',{cx:X(a),cy:Y(b),r:4.4,class:type === 'open' ? 'open' : 'closed'});
    }
    const crossX = line(0,top,0,bottom,'cross');
    const crossY = line(left,0,right,0,'cross');
    const dot = add('circle',{r:4.5,class:'probe'});
    const hide = () => {
      for (const node of [crossX,crossY,dot]) node.setAttribute('visibility','hidden');
    };
    hide();
    function locate(event) {
      const p = new DOMPoint(event.clientX,event.clientY).matrixTransform(svg.getScreenCTM().inverse());
      return [(p.x-left)/(right-left), (bottom-p.y)/(bottom-top)];
    }
    function probe(event) {
      hide();
      const [u,v] = locate(event);
      if (u<0 || u>1 || v<0 || v>1) return '';
      const a = xmin + u*(xmax-xmin);
      if (vertical.includes(a) || points.some(p => p[2] === 'open' && p[0] === a)) return '';
      let distance = Infinity, b, index;
      fns.forEach((fn,i) => {
        const value = fn(a), delta = Math.abs((value-ymin)/(ymax-ymin)-v);
        if (withinY(value) && delta < distance) { b=value; index=i; distance=delta; }
      });
      if (b === undefined) return '';
      for (const node of [crossX,crossY,dot]) node.removeAttribute('visibility');
      for (const key of ['x1','x2']) crossX.setAttribute(key,X(a));
      for (const key of ['y1','y2']) crossY.setAttribute(key,Y(b));
      dot.setAttribute('cx',X(a));
      dot.setAttribute('cy',Y(b));
      dot.setAttribute('class','probe series-'+index);
      const short = (n,span) => {
        const digits = Math.max(0, Math.ceil(Math.log10(1000/span)));
        return format(Number(n.toFixed(Math.max(3,digits))));
      };
      return 'x '+short(a,xmax-xmin)+'   y '+short(b,ymax-ymin);
    }
    return {svg,probe,hide,locate};
  }

  function interactive(spec) {
    const root = document.createElement('span');
    root.className = 'plot-card';
    const bar = document.createElement('span');
    bar.className = 'plot-bar';
    const readout = document.createElement('span');
    readout.className = 'plot-readout';
    bar.append(readout);
    let current = spec, graph = draw(spec), drag;
    const hint = curvesLabel(spec.curves);
    function curvesLabel(curves) {
      return curves.map(curve => 'y = ' + curve.replaceAll('*','·')).join('   ');
    }
    function button(text,title,action) {
      const button = document.createElement('button');
      button.type = 'button';
      button.textContent = text;
      button.title = title;
      button.setAttribute('aria-label',title);
      button.onclick = action;
      bar.append(button);
      return button;
    }
    const out = button('−','Zoom out',() => adjust(2));
    const reset = button('Reset','Reset view',() => replace(spec));
    const inside = button('+','Zoom in',() => adjust(.5));
    root.append(graph.svg,bar);
    function transform(scale,dx=0,dy=0) {
      const axis = ([a,b],delta) => {
        const mid = (a+b)/2 + delta*(b-a), radius = scale*(b-a)/2;
        return [mid-radius,mid+radius];
      };
      const x = axis(current.x,dx), y = axis(current.y,dy);
      return range(x) && range(y) ? {...spec,x,y} : null;
    }
    function adjust(scale,dx,dy) {
      const next = transform(scale,dx,dy);
      if (next) replace(next);
    }
    function replace(next) {
      const fresh = draw(next,false);
      graph.svg.replaceWith(fresh.svg);
      graph = fresh;
      current = next;
      bind();
    }
    function bind() {
      const {svg,probe,hide,locate} = graph;
      const clear = () => {
        hide();
        readout.textContent = hint;
        readout.classList.remove('coordinates');
      };
      clear();
      reset.disabled = current === spec;
      out.disabled = !transform(2);
      inside.disabled = !transform(.5);
      svg.onpointermove = e => {
        if (drag) return;
        const value = probe(e);
        if (!value) { clear(); return; }
        readout.textContent = value;
        readout.classList.add('coordinates');
      };
      svg.onpointerleave = clear;
      svg.onpointerdown = e => {
        if (e.button !== 0 || !e.isPrimary) return;
        svg.setPointerCapture(e.pointerId);
        drag = locate(e);
      };
      svg.onpointercancel = svg.onlostpointercapture = () => { drag = null; clear(); };
      svg.onpointerup = e => {
        if (!drag) return;
        const [u,v] = locate(e), dx = drag[0]-u, dy = drag[1]-v;
        drag = null;
        if (Math.hypot(dx,dy) > .01) adjust(1,dx,dy);
      };
    }
    bind();
    return root;
  }

  window.renderPlot = source => {
    try {
      require(source.length <= 4096);
      return interactive(JSON.parse(source));
    } catch {
      const notice = document.createElement('span');
      notice.className = 'plot-error';
      notice.textContent = 'Could not draw this graph. Ask for a revised plot.';
      return notice;
    }
  };
})();
