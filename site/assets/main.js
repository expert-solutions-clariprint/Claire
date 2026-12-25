// Progressive enhancements: syntax coloring for example blocks + scroll reveal.
(() => {
  const KEYWORDS = new Set([
    'let', 'in', 'if', 'else', 'for', 'while', 'return', 'true', 'false',
    'none', 'store', 'branch', 'assert', 'catch', 'try', 'contradiction!', 'U'
  ]);
  const TYPES = new Set([
    'object', 'thing', 'integer', 'float', 'string', 'boolean', 'list', 'set',
    'shape', 'circle', 'rect', 'item', 'man', 'woman', 'person'
  ]);
  const FUNCTIONS = new Set([
    'printf', 'length', 'inverse', 'area', 'total_area', 'describe', 'tier',
    'bound', 'search', 'wife', 'husband', 'f'
  ]);
  const TOKEN_RE = /(\/\/[^\n]*)|("(?:\\.|[^"\\])*")|(\b\d+(?:\.\d+)?\b)|([A-Za-z_][A-Za-z0-9_?!]*)|(->|:=|:\+|-=|<=|>=|<>|::|[&|%+*=<>])|(\s+)|([\s\S])/g;

  const span = (className, text) => {
    const el = document.createElement('span');
    el.className = className;
    el.textContent = text;
    return el;
  };

  function highlight(code) {
    const text = code.textContent;
    const frag = document.createDocumentFragment();
    let match;
    let lastDot = false;
    TOKEN_RE.lastIndex = 0;
    while ((match = TOKEN_RE.exec(text)) !== null) {
      const [tok, comment, str, num, ident, op, ws] = match;
      if (comment) {
        frag.appendChild(span('c-com', tok));
        lastDot = false;
      } else if (str) {
        frag.appendChild(span('c-str', tok));
        lastDot = false;
      } else if (num) {
        frag.appendChild(span('c-num', tok));
        lastDot = false;
      } else if (ident) {
        const after = text.slice(TOKEN_RE.lastIndex);
        let cls = null;
        if (KEYWORDS.has(ident)) cls = 'c-kw';
        else if (TYPES.has(ident)) cls = 'c-ty';
        else if (lastDot) cls = 'c-fld';
        else if (FUNCTIONS.has(ident) || /^\s*\(/.test(after)) cls = 'c-fn';
        frag.appendChild(cls ? span(cls, tok) : document.createTextNode(tok));
        lastDot = false;
      } else if (op) {
        frag.appendChild(span('c-op', tok));
        lastDot = tok === '.';
      } else if (ws) {
        frag.appendChild(document.createTextNode(tok));
      } else {
        frag.appendChild(document.createTextNode(tok));
        lastDot = tok === '.';
      }
    }
    code.replaceChildren(frag);
  }

  document.querySelectorAll('#examples pre code').forEach(highlight);

  const copyText = async (text) => {
    if (navigator.clipboard && window.isSecureContext) {
      await navigator.clipboard.writeText(text);
      return;
    }
    const area = document.createElement('textarea');
    area.value = text;
    area.setAttribute('readonly', '');
    area.style.position = 'fixed';
    area.style.opacity = '0';
    document.body.appendChild(area);
    area.select();
    document.execCommand('copy');
    area.remove();
  };

  document.querySelectorAll('pre').forEach((pre) => {
    const code = pre.querySelector('code');
    if (!code) return;
    const wrap = document.createElement('div');
    wrap.className = 'code-wrap';
    pre.parentNode.insertBefore(wrap, pre);
    wrap.appendChild(pre);

    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'copy-btn';
    button.textContent = 'Copy';
    button.setAttribute('aria-label', 'Copy code');
    button.title = 'Copy code';
    let timer;
    button.addEventListener('click', async () => {
      let text = code.textContent;
      if (pre.closest('.quickstart')) {
        text = text.replace(/^\$\s?/gm, '');
      }
      try {
        await copyText(text.replace(/\n$/, ''));
        button.textContent = 'Copied!';
        button.classList.add('copied');
        clearTimeout(timer);
        timer = setTimeout(() => {
          button.textContent = 'Copy';
          button.classList.remove('copied');
        }, 1600);
      } catch (err) {
        button.textContent = 'Copy failed';
        clearTimeout(timer);
        timer = setTimeout(() => { button.textContent = 'Copy'; }, 1600);
      }
    });
    wrap.appendChild(button);
  });

  const sections = document.querySelectorAll('.section');
  if (!('IntersectionObserver' in window) || !sections.length) return;
  sections.forEach((section) => {
    section.style.opacity = '0';
    section.style.transform = 'translateY(10px)';
    section.style.transition = 'opacity .45s ease, transform .45s ease';
  });
  const observer = new IntersectionObserver((entries) => {
    for (const entry of entries) {
      if (!entry.isIntersecting) continue;
      entry.target.style.opacity = '1';
      entry.target.style.transform = 'none';
      observer.unobserve(entry.target);
    }
  }, { threshold: 0.08 });
  sections.forEach((section) => observer.observe(section));
})();
