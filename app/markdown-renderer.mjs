import MarkdownIt from "markdown-it";
import markdownItKatex from "@traptitech/markdown-it-katex";

const markdown = new MarkdownIt({
  html: false,
  breaks: false,
  linkify: true,
  typographer: false,
});

markdown.use(markdownItKatex, {
  throwOnError: false,
  strict: "ignore",
  trust: false,
});

export const renderMarkdown = (source) => markdown.render(source);

globalThis.SymNoteMarkdown = { render: renderMarkdown };
