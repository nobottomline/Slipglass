// Start all bundled math fonts before the first answer. Tall matrix delimiters
// use a separate family that WebKit otherwise fetches on the first layout.
window.mathReady = Promise.all([...document.fonts]
  .filter(font => font.family.includes('KaTeX')).map(font => font.load()))
  .then(() => true, () => false);

// Reserve complete math spans before Markdown consumes backslashes. Leave code alone.
function tokenize(source, final) {
  const formulas = [];
  const start = /```|`|\\\[|\\\(|\$\$|(?<!\\)\$(?=[^\s$])/g;
  let text = '', last = 0, match;
  const prefix = 'LumaFormula' + crypto.getRandomValues(new Uint32Array(1))[0] + 'N';
  while ((match = start.exec(source))) {
    const token = match[0];
    const endToken = ({'\\[':'\\]', '\\(':'\\)'})[token] || token;
    const end = source.indexOf(endToken, start.lastIndex);
    text += source.slice(last,match.index);
    if (end < 0) {
      if (final || token.startsWith('`')) text += source.slice(match.index);
      return {text, formulas, prefix};
    }
    last = end + endToken.length;
    if (token.startsWith('`')) text += source.slice(match.index,last);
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
  const tree = DOMPurify.sanitize(marked.parse(text, {breaks:true}), {
    RETURN_DOM_FRAGMENT:true, ALLOWED_TAGS:['p','strong','em','del','blockquote','pre','code','br','hr','ul','ol','li','h1','h2','h3','h4','table','thead','tbody','th','tr','td','sup','sub'],ALLOWED_ATTR:[]
  });
  const walker=document.createTreeWalker(tree,NodeFilter.SHOW_TEXT);
  const nodes=[];
  while(walker.nextNode()) nodes.push(walker.currentNode);
  for(const node of nodes) {
    const parts=node.data.split(new RegExp(prefix+'(\\d+)Z','g'));
    if(parts.length===1) continue;
    node.replaceWith(...parts.map((part,i)=>{
      if(i%2===0) return part;
      const {tex,display}=formulas[Number(part)];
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
function turn(user) {
  const section = document.createElement('section');
  if (user) {
    const bubble = document.createElement('div');
    bubble.className = 'question';
    bubble.textContent = user;
    section.append(bubble);
  }
  const answer = document.createElement('article');
  section.append(answer);
  document.querySelector('main').append(section);
  return answer;
}

window.showThread = function(id, previous, user, text, final) {
  if (id < revision) return;
  const fresh = id !== revision;
  if (fresh) {
    revision = id;
    document.querySelector('main').replaceChildren();
    for (const entry of previous) showAnswer(entry.answer, true, turn(entry.user));
    active = turn(user);
  }
  const atEnd = document.documentElement.scrollHeight - innerHeight - scrollY < 38;
  if (text || final || !user) showAnswer(text, final, active);
  else active.textContent = 'Думаю…';
  active.classList.toggle('thinking', !text && !final);
  if (fresh && !previous.length) scrollTo(0, 0);
  else if (fresh || (atEnd && user)) {
    const top = active.parentNode.getBoundingClientRect().top + scrollY - 14;
    scrollTo(0, Math.min(top, document.documentElement.scrollHeight));
  }
};
