// Start all bundled math fonts before the first answer. Tall matrix delimiters
// use a separate family that WebKit otherwise fetches on the first layout.
window.mathReady = Promise.all([...document.fonts]
  .filter(font => font.family.includes('KaTeX')).map(font => font.load()))
  .then(() => true, () => false);

// Reserve complete math spans before Markdown consumes backslashes. Leave code alone.
function tokenize(source, final) {
  const formulas = [];
  let plots = 0;
  const start = /```|`|\\\[|\\\(|\$\$|(?<!\\)\$(?=[^\s$])/g;
  let text = '', last = 0, match;
  const prefix = 'LumaFormula' + crypto.getRandomValues(new Uint32Array(1))[0] + 'N';
  while ((match = start.exec(source))) {
    const token = match[0];
    const endToken = ({'\\[':'\\]', '\\(':'\\)'})[token] || token;
    const end = source.indexOf(endToken, start.lastIndex);
    text += source.slice(last,match.index);
    const plot = token === '```' && /^plot[ \t]*\r?\n/i.test(source.slice(start.lastIndex, start.lastIndex + 32));
    if (plot && end < 0) {
      text += final ? 'Incomplete graph. Ask for a revised plot.' : 'Drawing graph…';
      return {text, formulas, prefix};
    }
    // A dollar followed by another price is not a closing math delimiter.
    if (token === '$' && (end < 0 ? /^\d/.test(source.slice(start.lastIndex))
        : /\s/.test(source[end-1]) || /\d/.test(source[end+1] || ''))) {
      text += '$';
      last = start.lastIndex;
      continue;
    }
    if (end < 0) {
      if (final || token.startsWith('`')) text += source.slice(match.index);
      return {text, formulas, prefix};
    }
    last = end + endToken.length;
    if (plot) {
      text += prefix + formulas.length + 'Z';
      formulas.push({plot: ++plots <= 6 ? source.slice(start.lastIndex + 4, end).trim() : ''});
    } else if (token.startsWith('`')) text += source.slice(match.index,last);
    else {
      text += prefix + formulas.length + 'Z';
      formulas.push({tex:source.slice(start.lastIndex,end), display:token==='$$'||token==='\\['});
    }
    start.lastIndex = last;
  }
  return {text:text+source.slice(last), formulas, prefix};
}
window.showAnswer = function(source, final, root = document.querySelector('main')) {
  const {text, formulas, prefix} = tokenize(source, final);
  // Keep zoom, pan and the active pointer while following tokens stream in.
  const charts = root.querySelectorAll('.plot-card');
  let chart = 0;
  const tree = DOMPurify.sanitize(marked.parse(text, {breaks:true}), {
    RETURN_DOM_FRAGMENT:true, ALLOWED_TAGS:['a','p','strong','em','del','blockquote','pre','code','br','hr','ul','ol','li','h1','h2','h3','h4','table','thead','tbody','th','tr','td','sup','sub'],ALLOWED_ATTR:['href']
  });
  for (const link of tree.querySelectorAll('a')) {
    let url;
    try { url = new URL(link.getAttribute('href')); } catch {}
    if (url?.protocol !== 'https:' || url.username || url.password) {
      link.replaceWith(...link.childNodes);
    } else {
      link.href = url.href;
      link.title = url.hostname;
      link.rel = 'noreferrer noopener';
    }
  }
  const walker=document.createTreeWalker(tree,NodeFilter.SHOW_TEXT);
  const nodes=[];
  while(walker.nextNode()) nodes.push(walker.currentNode);
  for(const node of nodes) {
    const parts=node.data.split(new RegExp(prefix+'(\\d+)Z','g'));
    if(parts.length===1) continue;
    node.replaceWith(...parts.map((part,i)=>{
      if(i%2===0) return part;
      const {tex,display,plot}=formulas[Number(part)];
      if (plot !== undefined) {
        const prior = charts[chart];
        if (prior?.source === plot) { chart++; return prior; }
        const element = window.renderPlot(plot);
        if (element.classList.contains('plot-card')) { element.source = plot; chart++; }
        return element;
      }
      const span=document.createElement('span');
      try { katex.render(tex,span,{displayMode:display,trust:false,throwOnError:true,maxExpand:500,maxSize:10}); }
      catch { span.textContent=tex; span.className='unrendered'; }
      return span;
    }));
  }
  root.replaceChildren(tree);
};

// Keep the earlier turns in place while the current answer streams.
let revision = -1;
let active;
function turn(user, previews = []) {
  const section = document.createElement('section');
  if (user || previews.length) {
    const prompt = document.createElement('div');
    prompt.className = 'prompt';
    if (previews.length) {
      const gallery = document.createElement('div');
      gallery.className = 'previews';
      previews.forEach((data, i) => {
        const image = document.createElement('img');
        image.alt = 'Screenshot ' + (i + 1);
        image.draggable = false;
        image.src = 'data:image/jpeg;base64,' + data;
        gallery.append(image);
      });
      prompt.append(gallery);
    }
    if (user) {
      const bubble = document.createElement('div');
      bubble.className = 'question';
      bubble.textContent = user;
      prompt.append(bubble);
    }
    // Reserve the controls before the first chunk so finishing an answer
    // cannot move the line under the reader's eyes.
    const toolbar = document.createElement('div');
    toolbar.className = 'prompt-actions';
    prompt.append(toolbar);
    section.append(prompt);
  }
  const answer = document.createElement('article');
  section.append(answer);
  document.querySelector('main').append(section);
  return answer;
}

const icons = {
  edit: '<path d="m4 16-1 5 5-1L21 7l-4-4L4 16Zm10-10 4 4"/>',
  copy: '<rect x="8" y="8" width="13" height="13" rx="3"/><path d="M16 8V6a3 3 0 0 0-3-3H6a3 3 0 0 0-3 3v7a3 3 0 0 0 3 3h2"/>',
  copied: '<path d="m4 12 5 5L20 6"/>',
  retry: '<path d="M20.5 10a8.5 8.5 0 0 0-14.7-4L3.5 8.5m0-5v5h5M3.5 14a8.5 8.5 0 0 0 14.7 4l2.3-2.5m0 5v-5h-5"/>',
  research: '<path d="M12 6c-3-2-6-2-10-1v14c4-1 7-1 10 1 3-2 6-2 10-1V5c-4-1-7-1-10 1v14"/>',
  previous: '<path d="m15 6-6 6 6 6"/>',
  next: '<path d="m9 6 6 6-6 6"/>'
};
function setBusy(busy) {
  const main = document.querySelector('main');
  main.setAttribute('aria-busy', String(busy));
  for (const button of main.querySelectorAll('.actions button:not(.copy),button.edit')) {
    button.disabled = busy || button.hasAttribute('data-limit');
  }
}
function actions(article, index, selected, count) {
  const id = revision;
  const row = document.createElement('div');
  row.className = 'actions';
  function button(action, label, limit = false) {
    const item = document.createElement('button');
    item.className = action;
    if (limit) item.dataset.limit = '';
    function draw(icon, title) {
      item.classList.toggle('copied', icon === 'copied');
      item.title = title;
      item.setAttribute('aria-label', title);
      item.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true">' + icons[icon === 'copyPrompt' ? 'copy' : icon] + '</svg>';
    }
    const copy = action === 'copy' || action === 'copyPrompt';
    draw(action, label);
    let reset;
    item.onclick = async () => {
      if (item.disabled || id !== revision) return;
      if (!copy && action !== 'research') {
        setBusy(true);
        if (action === 'retry') item.classList.add('working');
      }
      let accepted = false;
      try {
        accepted = await window.webkit.messageHandlers.messageAction.postMessage({revision:id,index,action});
      } finally {
        if (id === revision && !accepted && !copy) {
          item.classList.remove('working');
          setBusy(false);
        }
      }
      if (accepted && copy) {
        clearTimeout(reset);
        draw('copied', 'Copied');
        reset = setTimeout(() => draw(action, label), 1400);
      }
    };
    target.append(item);
  }
  let target = row;
  if (article.previousElementSibling) {
    target = article.previousElementSibling.querySelector('.prompt-actions');
    button('copyPrompt', 'Copy message');
    button('edit', 'Edit message');
    target = row;
  }
  button('copy', 'Copy answer');
  button('retry', 'Regenerate answer');
  if (window.canResearch) button('research', 'Research this answer');
  if (count > 1) {
    button('previous', 'Previous version', selected === 0);
    row.append((selected + 1) + ' / ' + count);
    button('next', 'Next version', selected === count - 1);
  }
  article.after(row);
}

window.showThread = function(id, previous, user, text, final, selection = 0, versions = 1, anchor = -1, previews = []) {
  if (id < revision) return;
  const main = document.querySelector('main');
  const fresh = id !== revision;
  const position = () => main.children[anchor]?.getBoundingClientRect().top;
  const oldTop = position();
  if (fresh) {
    revision = id;
    main.replaceChildren();
    previous.forEach((entry, index) => {
      const article = turn(entry.user, entry.previews);
      showAnswer(entry.answer, true, article);
      actions(article, index, Number(entry.selection || 0), Number(entry.versions || 1));
    });
    active = turn(user, previews);
  }
  // Measure the old layout before replacing the streamed Markdown. A small
  // upward scroll is intentional. Only allow for fractional WebKit pixels.
  const offset = scrollY;
  const follow = fresh || document.documentElement.scrollHeight - innerHeight - offset <= 1;
  if (text || final || !active.previousElementSibling) showAnswer(text, final, active);
  else active.textContent = 'Thinking…';
  active.classList.toggle('thinking', !text && !final);
  if (final && !active.nextElementSibling) actions(active, main.children.length - 1, selection, versions);
  if (fresh || final) setBusy(!final);
  if (fresh && oldTop !== undefined && position() !== undefined) scrollBy(0, position() - oldTop);
  else if (follow) scrollTo(0, document.documentElement.scrollHeight);
  else if (scrollY !== offset) scrollTo(0, offset);
};
