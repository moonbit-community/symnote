(() => {
  const renderNode = (node) => {
    if (!(node instanceof HTMLElement) || !node.classList.contains("latex-output")) {
      return;
    }
    const source = node.dataset.latex;
    if (!source || node.dataset.renderedLatex === source || !globalThis.katex) {
      return;
    }
    try {
      globalThis.katex.render(source, node, {
        displayMode: true,
        throwOnError: false,
        strict: "ignore",
        trust: false,
      });
      node.dataset.renderedLatex = source;
    } catch {
      delete node.dataset.renderedLatex;
    }
  };

  const renderMarkdownNode = (node) => {
    if (!(node instanceof HTMLElement) || !node.classList.contains("markdown-output")) {
      return;
    }
    const source = node.dataset.markdown;
    if (
      source === undefined ||
      node.dataset.renderedMarkdown === source ||
      !globalThis.SymNoteMarkdown
    ) {
      return;
    }
    node.innerHTML = globalThis.SymNoteMarkdown.render(source);
    node.dataset.renderedMarkdown = source;
  };

  const renderAll = (root = document) => {
    if (root instanceof HTMLElement) {
      renderNode(root);
      renderMarkdownNode(root);
    }
    root.querySelectorAll?.(".latex-output[data-latex]").forEach(renderNode);
    root
      .querySelectorAll?.(".markdown-output[data-markdown]")
      .forEach(renderMarkdownNode);
  };

  const observer = new MutationObserver((records) => {
    for (const record of records) {
      record.addedNodes.forEach((node) => {
        if (node instanceof HTMLElement) {
          renderAll(node);
        }
      });
      if (record.type === "attributes" && record.target instanceof HTMLElement) {
        renderNode(record.target);
        renderMarkdownNode(record.target);
      }
    }
  });

  const start = () => {
    renderAll();
    observer.observe(document.body, {
      childList: true,
      subtree: true,
      attributes: true,
      attributeFilter: ["data-latex", "data-markdown"],
    });
  };

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start, { once: true });
  } else {
    start();
  }
})();
