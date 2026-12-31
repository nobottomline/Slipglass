// Shared by both WebViews. Model text is data, never a script or SVG fragment.
(() => {
  const functions = new Map(
    ['sqrt','abs','exp','log10','sin','cos','tan','asin','acos','atan','sinh','cosh','tanh']
      .map(name => [name, Math[name]]));
  functions.set('ln', Math.log);
  functions.set('log', Math.log);
  const require = condition => { if (!condition) throw new Error('Invalid plot'); };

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
      } else if (token === '(' || functions.has(token)) {
        const fn = functions.get(token);
        if (fn) require(tokens[pos++] === '(');
        const inner = expression();
        require(tokens[pos++] === ')');
        left = fn ? x => fn(inner(x)) : inner;
      } else {
        const value = token === 'pi' ? Math.PI : token === 'e' ? Math.E : Number(token);
        require(Number.isFinite(value));
        left = () => value;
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
          case '/': left = x => a(x) / b(x); break;
          case '^': left = x => a(x) ** b(x); break;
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
    const standard = String(+n.toPrecision(12));
    if (standard.length <= 6) return standard.replace('-', '−');
    const compact = n.toExponential(2).replace(/\.?0+e/, 'e').replace('e+', 'e');
    return compact.replaceAll('-', '−');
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

  function draw(spec) {
    const {x, y, curves, vertical = [], horizontal = [], points = []} = spec;
    require(range(x) && range(y) && Array.isArray(curves) && curves.length && curves.length <= 4);
    for (const lines of [vertical, horizontal])
      require(Array.isArray(lines) && lines.length <= 12 && lines.every(finite));
    require(Array.isArray(points) && points.length <= 40 && points.every(p =>
      Array.isArray(p) && finite(p[0]) && finite(p[1]) &&
      (p.length === 2 || p.length === 3 && ['open','closed'].includes(p[2]))));
    const fns = curves.map(compile);
    const [xmin, xmax] = x, [ymin, ymax] = y;
    const left = 43, right = 373, top = 18, bottom = 276;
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
    const xTicks = ticks(xmin, xmax, 8), yTicks = ticks(ymin, ymax, 7);
    let last = -Infinity;
    for (const t of xTicks) {
      line(X(t),top,X(t),bottom,'grid');
      const value = format(t);
      if (X(t) - last >= 12 + value.length * 4) {
        const text = label(X(t), bottom + 21, value);
        if (value.length > 6) text.setAttribute('textLength', 44);
        last = X(t) + value.length * 4;
      }
    }
    for (const t of yTicks) {
      line(left,Y(t),right,Y(t),'grid');
      const text = label(left-8, Y(t)+5, format(t), 'end');
      if (format(t).length > 4) text.setAttribute('textLength', 32);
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
      require(path.length);
      add('path',{d:path,class:'curve series-'+index});
    });
    for (const [a,b,type] of points) {
      if (withinX(a) && withinY(b))
        add('circle',{cx:X(a),cy:Y(b),r:4.4,class:type === 'open' ? 'open' : 'closed'});
    }
    return svg;
  }

  window.renderPlot = source => {
    try {
      require(source.length <= 4096);
      return draw(JSON.parse(source));
    } catch {
      const notice = document.createElement('span');
      notice.className = 'plot-error';
      notice.textContent = 'Could not draw this graph. Ask for a revised plot.';
      return notice;
    }
  };
})();
