'use strict';
let observer;
async function renderReply(source, fontSize, dark) {
    const root = document.querySelector('article');
    document.documentElement.style.fontSize = fontSize + 'px';
    document.documentElement.style.colorScheme = dark ? 'dark' : 'light';
    const formulas = [];
    // Preserve TeX escapes and underscores while parsing surrounding Markdown.
    const protectedText = source.replace(/\x60{3}[\s\S]*?\x60{3}|\x60[^\n\x60]+\x60|\\\[[\s\S]*?\\\]|\\\(.+?\\\)|\$\$[\s\S]*?\$\$|\$[^\n$]+\$/g, s => {
        if (s.startsWith('\x60')) return s;
        formulas.push(s);
        return '\uE000' + (formulas.length - 1) + '\uE001';
    });
    const html = marked.parse(protectedText, {breaks: true, gfm: true});
    root.innerHTML = DOMPurify.sanitize(html, {
        ALLOWED_TAGS: ['p','blockquote','strong','em','del','h1','h2','h3','h4','h5','h6','ul','ol','li','br','pre','code','hr','table','thead','tbody','tr','th','td','sub','sup'],
        ALLOWED_ATTR: ['class'], ALLOW_DATA_ATTR: false
    });
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) {
        const node = walker.currentNode;
        node.nodeValue = node.nodeValue.replace(/\uE000(\d+)\uE001/g, (s, i) => formulas[i] ?? s);
    }
    renderMathInElement(root, {trust: false, throwOnError: false, maxSize: 50, maxExpand: 500, delimiters: [
        {left:'$$',right:'$$',display:true}, {left:'\\[',right:'\\]',display:true},
        {left:'\\(',right:'\\)',display:false}, {left:'$',right:'$',display:false}
    ]});
    const diagrams = root.querySelectorAll('pre code.language-mermaid');
    if (diagrams.length) {
        await new Promise((resolve, reject) => {
            const script = document.createElement('script');
            script.src = 'mermaid.min.js';
            script.onload = resolve;
            script.onerror = reject;
            document.head.append(script);
        });
        mermaid.initialize({startOnLoad:false, securityLevel:'strict', theme:dark?'dark':'default', suppressErrorRendering:true, flowchart:{htmlLabels:false}});
        for (const [i, block] of diagrams.entries()) {
            try {
                const diagram = await mermaid.render('diagram'+i, block.textContent.trim());
                const figure = document.createElement('figure');
                figure.innerHTML = diagram.svg;
                block.parentNode.replaceWith(figure);
            } catch { /* Invalid diagrams stay visible as source. */ }
        }
    }
    await document.fonts.ready;
    const update = () => window.webkit.messageHandlers.layout.postMessage(Math.ceil(root.getBoundingClientRect().height));
    observer = new ResizeObserver(update);
    observer.observe(root);
    update();
    return root.querySelectorAll('.katex,figure svg').length;
}
