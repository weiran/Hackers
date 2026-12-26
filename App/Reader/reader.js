// Runs after defuddle.js, in an isolated content world the page cannot access.
globalThis.readArticle = () => {
  const Extractor = Defuddle.default || Defuddle;
  // Collapsed sections (mobile Wikipedia, accordions) are part of the article. Only this
  // content world sees the override, so the live page is never mutated.
  document.cloneNode = function (deep) {
    const copy = Document.prototype.cloneNode.call(this, deep);
    for (const e of copy.querySelectorAll('[hidden="until-found"]')) e.removeAttribute('hidden');
    // MathJax 2 keeps each formula's source beside its rendering. Defuddle drops formulas after
    // the first in a paragraph, so hand it the TeX source on its own.
    for (const source of copy.querySelectorAll('script[type^="math/tex"]')) {
      const block = source.type.includes('display');
      const rendered = source.id && copy.getElementById(source.id + '-Frame');
      if (rendered) (rendered.closest('.MathJax_Display, .MathJax_SVG_Display') || rendered).remove();
      if (source.previousElementSibling?.matches('.MathJax_Preview')) source.previousElementSibling.remove();
      const formula = copy.createElement('span');
      formula.dataset.latex = source.textContent;
      if (block) formula.dataset.display = 'block';
      source.replaceWith(formula);
    }
    return copy;
  };
  let result;
  try {
    result = new Extractor(document, { url: location.href, useAsync: false, includeReplies: false }).parse();
  } finally {
    delete document.cloneNode;
  }
  const article = new DOMParser().parseFromString(result.content || '', 'text/html');
  let title = (result.title || document.title || '').trim();
  // Many sites repeat the headline inside the article or append their name to document.title.
  const heading = article.body.querySelector('h1, h2');
  const first = article.body.querySelector('h1, h2, h3, p, img, pre, ul, ol, table, blockquote');
  const plain = s => s.replace(/\s+/g, ' ').trim().toLowerCase();
  if (heading && heading === first && plain(heading.textContent) && plain(title).includes(plain(heading.textContent))) {
    title = heading.textContent.trim();
    heading.remove();
  }
  // Scripts are disabled in Reader, so embedded players cannot start. Link to them instead.
  for (const frame of article.body.querySelectorAll('iframe')) {
    const link = article.createElement('a');
    link.href = frame.src;
    try {
      link.textContent = 'Open on ' + new URL(frame.src).hostname.replace(/^www\./, '');
    } catch {
      frame.remove();
      continue;
    }
    const p = article.createElement('p');
    p.className = 'embed';
    p.append(link);
    frame.replaceWith(p);
  }
  // Page metadata often names the publisher or CMS author. Only credit names readers can see.
  const visible = plain(document.body.innerText || '');
  const credit = name =>
    name && name.split(/,|&|\band\b/).some(n => n.trim() && visible.includes(plain(n))) ? name : null;
  const text = (article.body.textContent || '').replace(/\s+/g, ' ').trim();
  return {
    title,
    text: text.length,
    html: article.body.innerHTML,
    byline: credit(result.author),
    language: result.language || document.documentElement.lang || null,
    direction: getComputedStyle(document.body).direction,
  };
};
