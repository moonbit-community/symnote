import assert from "node:assert/strict";
import test from "node:test";

const loadRenderer = () =>
  import("../app/markdown-renderer.mjs").catch(() => null);

test("markdown renderer produces document structure", async () => {
  const renderer = await loadRenderer();
  assert.ok(renderer, "markdown renderer should exist");
  const html = renderer.renderMarkdown("# Heading\n\n- first\n- second");
  assert.match(html, /<h1>Heading<\/h1>/);
  assert.match(html, /<li>first<\/li>/);
});

test("markdown renderer escapes raw HTML", async () => {
  const renderer = await loadRenderer();
  assert.ok(renderer, "markdown renderer should exist");
  const html = renderer.renderMarkdown("<script>alert('x')</script>");
  assert.doesNotMatch(html, /<script>/);
  assert.match(html, /&lt;script&gt;/);
});

test("markdown renderer rejects executable links", async () => {
  const renderer = await loadRenderer();
  assert.ok(renderer, "markdown renderer should exist");
  const html = renderer.renderMarkdown("[unsafe](javascript:alert('x'))");
  assert.doesNotMatch(html, /href=["']javascript:/i);
});

test("markdown renderer emits KaTeX for inline math", async () => {
  const renderer = await loadRenderer();
  assert.ok(renderer, "markdown renderer should exist");
  const html = renderer.renderMarkdown("Euler wrote $e^{i\\pi}+1=0$.");
  assert.match(html, /class="katex"/);
});
