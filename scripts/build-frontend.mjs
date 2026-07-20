import {
  cpSync,
  existsSync,
  mkdirSync,
  readFileSync,
  writeFileSync,
} from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";
import { buildSync } from "esbuild";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const result = spawnSync(
  "moon",
  ["build", "frontend", "--target", "js", "--release", "--warn-list", "-20"],
  { cwd: root, env: process.env, encoding: "utf8", stdio: "inherit" },
);

if (result.status !== 0) {
  process.exit(result.status ?? 1);
}

const frontendCandidates = [
  join(root, "_build/js/release/build/CAIMEOX/symnote/frontend/frontend.js"),
  join(root, "../_build/js/release/build/CAIMEOX/symnote/frontend/frontend.js"),
];
const frontendSource = frontendCandidates.find(existsSync);
if (!frontendSource) {
  throw new Error("MoonBit frontend output was not found.");
}

const katexRoot = join(root, "node_modules/katex/dist");
if (!existsSync(join(katexRoot, "katex.min.js"))) {
  throw new Error("KaTeX is missing. Run npm install in symnote first.");
}

const generatedDir = join(root, "app/generated");
mkdirSync(generatedDir, { recursive: true });
cpSync(frontendSource, join(generatedDir, "frontend.js"));

const lucideRoot = join(root, "node_modules/lucide-static/icons");
const iconNames = [
  "braces",
  "calculator",
  "check",
  "copy",
  "database",
  "download",
  "ellipsis",
  "file-text",
  "import",
  "menu",
  "palette",
  "panel-right-open",
  "pencil",
  "pilcrow",
  "pin",
  "pin-off",
  "play",
  "plus",
  "rotate-ccw",
  "save",
  "search",
  "settings",
  "sigma",
  "trash-2",
  "upload",
  "wrench",
  "x",
];
const iconCss = iconNames
  .map((name) => {
    const path = join(lucideRoot, `${name}.svg`);
    if (!existsSync(path)) {
      throw new Error(`Lucide icon ${name} was not found.`);
    }
    const svg = readFileSync(path, "utf8").replaceAll("currentColor", "black");
    const data = Buffer.from(svg).toString("base64");
    return `.ui-icon[data-icon="${name}"]{--ui-icon:url("data:image/svg+xml;base64,${data}")}`;
  })
  .join("\n");
writeFileSync(join(generatedDir, "icons.css"), iconCss);
buildSync({
  entryPoints: [join(root, "app/markdown-renderer.mjs")],
  outfile: join(generatedDir, "markdown.js"),
  bundle: true,
  format: "iife",
  platform: "browser",
  target: ["chrome120"],
  minify: true,
  logLevel: "warning",
});

const fontMime = (name) => {
  if (name.endsWith(".woff2")) return "font/woff2";
  if (name.endsWith(".woff")) return "font/woff";
  return "font/ttf";
};
const katexCss = readFileSync(join(katexRoot, "katex.min.css"), "utf8").replace(
  /url\(fonts\/([^)]+)\)/g,
  (_, name) => {
    const data = readFileSync(join(katexRoot, "fonts", name)).toString("base64");
    return `url(data:${fontMime(name)};base64,${data})`;
  },
);
const appCss = readFileSync(join(root, "app/app.css"), "utf8");
const generatedIconCss = readFileSync(join(generatedDir, "icons.css"), "utf8");
const katexJs = readFileSync(join(katexRoot, "katex.min.js"), "utf8");
const loaderJs = readFileSync(join(root, "app/katex-loader.js"), "utf8");
const markdownJs = readFileSync(join(generatedDir, "markdown.js"), "utf8");
const frontendJs = readFileSync(frontendSource, "utf8");
const escapeScript = (source) => source.replace(/<\/script/gi, "<\\/script");
const bundle = readFileSync(join(root, "app/index.html"), "utf8")
  .replace(
    '<link rel="stylesheet" href="./vendor/katex/katex.min.css" />',
    () => `<style data-asset="katex">${katexCss}</style>`,
  )
  .replace(
    '<link rel="stylesheet" href="./app.css" />',
    () => `<style data-asset="symnote">${appCss}</style>`,
  )
  .replace(
    '<link rel="stylesheet" href="./generated/icons.css" />',
    () => `<style data-asset="lucide">${generatedIconCss}</style>`,
  )
  .replace(
    '<script defer src="./vendor/katex/katex.min.js"></script>',
    () => `<script>${escapeScript(katexJs)}</script>`,
  )
  .replace(
    '<script defer src="./generated/markdown.js"></script>',
    () => `<script>${escapeScript(markdownJs)}</script>`,
  )
  .replace(
    '<script defer src="./katex-loader.js"></script>',
    () => `<script>${escapeScript(loaderJs)}</script>`,
  )
  .replace(
    '<script defer src="./generated/frontend.js"></script>',
    () =>
      `<script>document.addEventListener("DOMContentLoaded", () => {\n${escapeScript(frontendJs)}\n}, { once: true });</script>`,
  );
writeFileSync(join(root, "app/bundle.html"), bundle);

console.log("SymNote frontend, local KaTeX, and native bundle are ready.");
