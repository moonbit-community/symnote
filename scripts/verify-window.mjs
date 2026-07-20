import { readFile, realpath, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve, sep } from "node:path";

const endpoint =
  process.env.SYMNOTE_CDP_ENDPOINT ??
  process.env.SYMGUI_CDP_ENDPOINT ??
  "http://127.0.0.1:9222";
const smoke = process.argv.includes("--smoke");
const probeBridge = process.argv.includes("--probe-bridge");
const mobile = process.argv.includes("--mobile");
const blocks = process.argv.includes("--blocks");
const blocksRoot = process.env.SYMNOTE_BLOCKS_ROOT;
if (
  blocks &&
  (process.env.SYMNOTE_BLOCKS_ISOLATED !== "1" || !blocksRoot)
) {
  throw new Error(
    "--blocks requires SYMNOTE_BLOCKS_ISOLATED=1 and SYMNOTE_BLOCKS_ROOT.",
  );
}
const screenshotPath =
  process.env.SYMNOTE_SCREENSHOT ??
  (mobile ? "/tmp/symnote-mobile.png" : "/tmp/symnote-window.png");
const blockScreenshotPath =
  process.env.SYMNOTE_BLOCK_SCREENSHOT ?? "/tmp/symnote-markdown-block.png";

const targets = await fetch(`${endpoint}/json/list`).then((response) => response.json());
const target = targets.find((item) => item.type === "page" && item.title === "SymNote");
if (!target) {
  throw new Error("The SymNote DevTools target is not available.");
}

const socket = new WebSocket(target.webSocketDebuggerUrl);
await new Promise((resolve, reject) => {
  socket.addEventListener("open", resolve, { once: true });
  socket.addEventListener("error", reject, { once: true });
});

let nextId = 1;
const pending = new Map();
const runtimeEvents = [];
socket.addEventListener("message", (event) => {
  const message = JSON.parse(event.data);
  if (!message.id || !pending.has(message.id)) {
    if (message.method === "Runtime.exceptionThrown" || message.method === "Runtime.consoleAPICalled") {
      runtimeEvents.push(message);
    }
    return;
  }
  const { resolve, reject } = pending.get(message.id);
  pending.delete(message.id);
  if (message.error) {
    reject(new Error(message.error.message));
  } else {
    resolve(message.result);
  }
});

const command = (method, params = {}) => {
  const id = nextId++;
  socket.send(JSON.stringify({ id, method, params }));
  return new Promise((resolve, reject) => pending.set(id, { resolve, reject }));
};

const evaluate = async (expression) => {
  const response = await command("Runtime.evaluate", {
    expression,
    awaitPromise: true,
    returnByValue: true,
  });
  if (response.exceptionDetails) {
    throw new Error(response.exceptionDetails.text);
  }
  return response.result.value;
};

const waitFor = async (expression, timeoutMs = 8000) => {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await evaluate(expression)) {
      return;
    }
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  throw new Error(`Timed out waiting for: ${expression}`);
};

const clickExpression = async (elementExpression) => {
  const point = await evaluate(`(() => {
    const element = ${elementExpression};
    if (!element) return null;
    const rect = element.getBoundingClientRect();
    return { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 };
  })()`);
  if (!point) {
    throw new Error(`Element was not found: ${elementExpression}`);
  }
  await command("Input.dispatchMouseEvent", {
    type: "mousePressed",
    x: point.x,
    y: point.y,
    button: "left",
    clickCount: 1,
  });
  await command("Input.dispatchMouseEvent", {
    type: "mouseReleased",
    x: point.x,
    y: point.y,
    button: "left",
    clickCount: 1,
  });
};

const clickSelector = (selector) =>
  clickExpression(`document.querySelector(${JSON.stringify(selector)})`);

const clickCellMenuItem = async (label, menuIndex = 0) => {
  await evaluate(`(() => {
    const menu = document.querySelectorAll('.cell-menu')[${menuIndex}];
    if (!menu) return false;
    menu.open = true;
    return true;
  })()`);
  await waitFor("Boolean(document.querySelector('.cell-menu[open]'))");
  const menuFitsViewport = await evaluate(`(() => {
    const menu = document.querySelectorAll('.cell-menu')[${menuIndex}];
    const popover = menu?.querySelector('.cell-popover');
    if (!popover) return false;
    const rect = popover.getBoundingClientRect();
    return rect.left >= -1 && rect.right <= innerWidth + 1 &&
      rect.top >= -1 && rect.bottom <= innerHeight + 1;
  })()`);
  if (!menuFitsViewport) {
    throw new Error(`Cell menu ${menuIndex} is clipped by the viewport.`);
  }
  await clickExpression(
    `(() => {
      const menu = document.querySelectorAll('.cell-menu')[${menuIndex}];
      return [...menu.querySelectorAll('button')]
        .find((button) => button.textContent.trim() === ${JSON.stringify(label)});
    })()`,
  );
};

const fillSelector = async (selector, value) => {
  await evaluate(`(() => {
    const element = document.querySelector(${JSON.stringify(selector)});
    if (!element) return false;
    element.focus();
    element.select();
    return true;
  })()`);
  await command("Input.insertText", { text: value });
};

const readPersistedActiveNotebook = () =>
  evaluate(`(async () => {
    const state = await globalThis.__MoonBit__.symnote.bootstrap({ active_id: '' });
    return globalThis.__MoonBit__.symnote.loadNotebook({ id: state.active_notebook.id });
  })()`);

await command("Runtime.enable");
await command("Page.enable");
await command("Page.bringToFront");
await command("Page.setWebLifecycleState", { state: "active" });
await command("Emulation.setFocusEmulationEnabled", { enabled: true });
if (mobile) {
  await command("Emulation.setDeviceMetricsOverride", {
    width: 390,
    height: 760,
    deviceScaleFactor: 1,
    mobile: true,
    screenWidth: 390,
    screenHeight: 760,
  });
  await evaluate("new Promise((resolve) => setTimeout(() => resolve(true), 250))");
}
try {
  await waitFor("Boolean(document.querySelector('.app-shell'))");
} catch (error) {
  const diagnostics = await evaluate(`(() => ({
    readyState: document.readyState,
    bodyText: document.body.innerText,
    bodyHtml: document.body.innerHTML.slice(0, 3000),
    scripts: [...document.scripts].map((script) => ({ src: script.src, readyState: script.readyState })),
  }))()`);
  socket.close();
  throw new Error(`${error.message}\n${JSON.stringify({ diagnostics, runtimeEvents }, null, 2)}`);
}

let detailsVerified = false;
let detailsAvailable = false;
let settingsVerified = false;
let workspaceFingerprint = null;
let blockWorkflowVerified = false;
if (blocks) {
  const markdownSource =
    "## Research note\n\nA useful identity is $e^{i\\pi}+1=0$.\n\n    exact_code()\n";
  const revisedMarkdownSource =
    "## Revised note\n\nThe identity $x^2-y^2=(x-y)(x+y)$ is exact.\n";
  await evaluate(`(() => {
    globalThis.__symnoteBlockEvents = [];
    for (const type of ['pointerdown', 'mousedown', 'mouseup', 'click', 'input', 'submit']) {
      document.addEventListener(type, (event) => {
        globalThis.__symnoteBlockEvents.push({
          type,
          trusted: event.isTrusted,
          target: event.target?.title || event.target?.className || event.target?.tagName,
        });
      }, true);
    }
    return true;
  })()`);
  const initialCells = await evaluate(
    "document.querySelectorAll('.notebook-cell').length",
  );
  const blockBootstrap = await evaluate(
    "globalThis.__MoonBit__.symnote.bootstrap({ active_id: '' })",
  );
  const expectedRoot = await realpath(resolve(blocksRoot));
  const actualRoot = await realpath(blockBootstrap.storage_path);
  const canonicalTemporaryRoots = [
    await realpath(tmpdir()),
    await realpath("/tmp"),
  ];
  if (actualRoot !== expectedRoot) {
    throw new Error(
      `--blocks storage mismatch: app=${actualRoot}, expected=${expectedRoot}`,
    );
  }
  if (
    !canonicalTemporaryRoots.some((root) => expectedRoot.startsWith(root + sep))
  ) {
    throw new Error(`--blocks refused non-temporary storage: ${expectedRoot}`);
  }
  const marker = await readFile(
    join(expectedRoot, ".symnote-verifier-root"),
    "utf8",
  );
  if (marker !== "symnote-window-verifier\n") {
    throw new Error("--blocks verifier marker is missing or invalid.");
  }
  if (
    initialCells !== 0 ||
    blockBootstrap.notebooks.length !== 1 ||
    blockBootstrap.active_notebook.cells.length !== 0 ||
    blockBootstrap.notebooks[0].id !== blockBootstrap.active_notebook.id
  ) {
    throw new Error("--blocks requires an isolated empty SymNote data directory.");
  }
  const textModeSelected = await evaluate(
    "document.querySelector(\".composer-mode-button[title='Text block']\").classList.contains('is-selected')",
  );
  if (!textModeSelected) {
    await clickSelector(".composer-mode-button[title='Text block']");
  }
  try {
    await waitFor("document.querySelector(\".composer-mode-button[title='Text block']\").classList.contains('is-selected')");
  } catch (error) {
    const modeDiagnostics = await evaluate(`(() => {
      const button = document.querySelector(".composer-mode-button[title='Text block']");
      const rect = button.getBoundingClientRect();
      const hit = document.elementFromPoint(rect.left + rect.width / 2, rect.top + rect.height / 2);
      return {
        events: globalThis.__symnoteBlockEvents,
        button: button.outerHTML,
        hit: hit?.outerHTML,
        active: document.activeElement?.outerHTML,
        hasFocus: document.hasFocus(),
        visibility: document.visibilityState,
      };
    })()`);
    throw new Error(`${error.message}\n${JSON.stringify({ modeDiagnostics, runtimeEvents }, null, 2)}`);
  }
  await fillSelector(
    "#expression-input",
    markdownSource,
  );
  await waitFor("!document.querySelector('.run-button').disabled");
  await clickSelector(".run-button");
  try {
    await waitFor("document.querySelectorAll('.markdown-cell').length === 1", 20000);
  } catch (error) {
    const submitDiagnostics = await evaluate(`(() => {
      const button = document.querySelector('.run-button');
      const rect = button.getBoundingClientRect();
      return {
        events: globalThis.__symnoteBlockEvents,
        button: button.outerHTML,
        hit: document.elementFromPoint(
          rect.left + rect.width / 2,
          rect.top + rect.height / 2,
        )?.outerHTML,
        form: button.form?.outerHTML,
        active: document.activeElement?.outerHTML,
        hasFocus: document.hasFocus(),
        visibility: document.visibilityState,
      };
    })()`);
    throw new Error(`${error.message}\n${JSON.stringify({ submitDiagnostics, runtimeEvents }, null, 2)}`);
  }
  await waitFor("document.querySelector('.markdown-output h2')?.textContent === 'Research note'");
  await waitFor("document.querySelector('.markdown-output pre code')?.textContent === 'exact_code()\\n'");
  await waitFor(
    `document.querySelector('.markdown-output')?.dataset.markdown === ${JSON.stringify(markdownSource)}`,
  );
  await waitFor("document.querySelectorAll('.markdown-output .katex').length > 0");
  await waitFor("document.querySelector('.status-right').textContent.includes('Saved')", 20000);

  await fillSelector("#expression-input", "A neighboring paragraph.\n");
  await waitFor("!document.querySelector('.run-button').disabled");
  await clickSelector(".run-button");
  await waitFor("document.querySelectorAll('.markdown-cell').length === 2", 20000);
  await waitFor("document.querySelector('.status-right').textContent.includes('Saved')", 20000);
  const persistedMarkdown = await readPersistedActiveNotebook();
  if (
    persistedMarkdown.cells.length !== 2 ||
    persistedMarkdown.cells[0].source !== markdownSource ||
    persistedMarkdown.cells[1].source !== "A neighboring paragraph.\n"
  ) {
    throw new Error("Persisted Markdown blocks did not match the edited notebook.");
  }

  await clickCellMenuItem("Edit", 0);
  await waitFor("Boolean(document.querySelector('.block-editor-input'))");
  await fillSelector(".block-editor-input", revisedMarkdownSource);
  await waitFor("!document.querySelector('.block-editor .emphasized-icon').disabled");

  await clickCellMenuItem("Edit");
  await waitFor(
    "document.querySelector('.error-notification')?.textContent.includes('Save or cancel')",
  );
  await waitFor(
    `document.querySelector('.block-editor-input')?.value === ${JSON.stringify(revisedMarkdownSource)}`,
  );
  await clickSelector(".block-editor .emphasized-icon");
  await waitFor("document.querySelector('.markdown-output h2')?.textContent === 'Revised note'", 20000);
  await waitFor(
    `document.querySelector('.markdown-output')?.dataset.markdown === ${JSON.stringify(revisedMarkdownSource)}`,
  );
  await waitFor("!document.querySelector('.block-editor-input')");
  await waitFor("document.querySelector('.status-right').textContent.includes('Saved')", 20000);

  const blockScreenshot = await command("Page.captureScreenshot", {
    format: "png",
    captureBeyondViewport: false,
  });
  await writeFile(blockScreenshotPath, Buffer.from(blockScreenshot.data, "base64"));

  await clickCellMenuItem("Delete", 0);
  await waitFor("Boolean(document.querySelector('.confirm-dialog'))");
  await clickSelector(".confirm-dialog .danger-button");
  await waitFor("document.querySelectorAll('.notebook-cell').length === 1", 20000);
  await waitFor("document.querySelector('.status-right').textContent.includes('Saved')", 20000);

  await clickCellMenuItem("Delete", 0);
  await waitFor("Boolean(document.querySelector('.confirm-dialog'))");
  await clickSelector(".confirm-dialog .danger-button");
  await waitFor("document.querySelectorAll('.notebook-cell').length === 0", 20000);
  await waitFor("document.querySelector('.status-right').textContent.includes('Saved')", 20000);
  const persistedAfterMarkdownDelete = await readPersistedActiveNotebook();
  if (persistedAfterMarkdownDelete.cells.length !== 0) {
    throw new Error("Deleted Markdown blocks remained in persisted storage.");
  }

  await clickSelector(".composer-mode-button[title='Math block']");
  await waitFor("document.querySelector(\".composer-mode-button[title='Math block']\").classList.contains('is-selected')");
  await fillSelector("#expression-input", "x + x");
  await waitFor("!document.querySelector('.run-button').disabled");
  await clickSelector(".run-button");
  await waitFor("document.querySelectorAll('.math-cell').length === 1", 20000);
  await waitFor("document.querySelectorAll('.math-cell .latex-output .katex').length > 0", 20000);
  const initialMathLatex = await evaluate(
    "document.querySelector('.math-cell .latex-output').dataset.latex",
  );

  await clickCellMenuItem("Edit");
  await waitFor("Boolean(document.querySelector('.block-editor-input'))");
  await fillSelector(".block-editor-input", "x + x + x");
  await waitFor("!document.querySelector('.block-editor .emphasized-icon').disabled");
  await clickSelector(".block-editor .emphasized-icon");
  await waitFor("document.querySelector('.math-source')?.textContent === 'x + x + x'", 20000);
  await waitFor(
    `document.querySelector('.math-cell .latex-output')?.dataset.latex !== ${JSON.stringify(initialMathLatex)}`,
    20000,
  );
  await waitFor("document.querySelectorAll('.math-cell .latex-output .katex').length > 0", 20000);
  await waitFor("document.querySelector('.status-right').textContent.includes('Saved')", 20000);
  const persistedMath = await readPersistedActiveNotebook();
  if (
    persistedMath.cells.length !== 1 ||
    persistedMath.cells[0].source !== "x + x + x"
  ) {
    throw new Error("Edited Math block was not persisted in place.");
  }

  await clickCellMenuItem("Delete");
  await waitFor("Boolean(document.querySelector('.confirm-dialog'))");
  await clickSelector(".confirm-dialog .danger-button");
  await waitFor("document.querySelectorAll('.notebook-cell').length === 0", 20000);
  await waitFor("document.querySelector('.status-right').textContent.includes('Saved')", 20000);
  const persistedAfterMathDelete = await readPersistedActiveNotebook();
  if (persistedAfterMathDelete.cells.length !== 0) {
    throw new Error("Deleted Math block remained in persisted storage.");
  }
  blockWorkflowVerified = true;
}
if (smoke) {
  await evaluate(`(() => {
    globalThis.__symnoteVerificationEvents = [];
    if (!globalThis.__symnoteVerificationListening) {
      document.addEventListener('click', (event) => {
        globalThis.__symnoteVerificationEvents.push({
          target: event.target?.textContent?.trim() ?? event.target?.tagName,
          className: event.target?.className ?? '',
          path: event.composedPath().slice(0, 5).map((node) => node?.className || node?.tagName),
        });
      }, true);
      globalThis.__symnoteVerificationListening = true;
    }
    return true;
  })()`);
  if (await evaluate("Boolean(document.querySelector('.inspector'))")) {
    await clickSelector(".inspector .icon-button");
    await waitFor("!document.querySelector('.inspector')");
  }
  if (await evaluate("Boolean(document.querySelector('.settings-window'))")) {
    await evaluate(`(() => {
      const button = [...document.querySelectorAll('.settings-close, .settings-close-mobile')]
        .find((node) => getComputedStyle(node).display !== 'none');
      button?.click();
      return true;
    })()`);
    await waitFor("!document.querySelector('.settings-window')");
  }
  workspaceFingerprint = await evaluate(`(() => ({
    title: document.querySelector('.notebook-title-input')?.value ?? null,
    notebooks: document.querySelectorAll('.notebook-row').length,
    cells: document.querySelectorAll('.notebook-cell').length,
  }))()`);
  const cellCount = await evaluate("document.querySelectorAll('.notebook-cell').length");
  if (cellCount > 0) {
    const mathCellCount = await evaluate(
      "document.querySelectorAll('.math-cell').length",
    );
    if (mathCellCount > 0) {
      await waitFor(
        `document.querySelectorAll('.math-cell .latex-output .katex').length >= ${mathCellCount}`,
      );
    }
    detailsAvailable = await evaluate(`(() => {
      const menus = [...document.querySelectorAll('.cell-menu')];
      const menu = [...menus].reverse().find((candidate) =>
        [...candidate.querySelectorAll('button')]
          .some((node) => node.textContent.trim() === 'Details')
      ) ?? menus[menus.length - 1];
      menu.open = true;
      const button = [...menu.querySelectorAll('button')]
        .find((node) => node.textContent.trim() === 'Details');
      button?.click();
      return Boolean(button);
    })()`);
    if (detailsAvailable) {
      try {
        await waitFor("Boolean(document.querySelector('.inspector'))");
      } catch (error) {
        const detailsDiagnostics = await evaluate(`(() => ({
          events: globalThis.__symnoteVerificationEvents,
          openMenus: document.querySelectorAll('.cell-menu[open]').length,
          menuCount: document.querySelectorAll('.cell-menu').length,
          detailsButtons: [...document.querySelectorAll('.cell-menu button')].map((button) => ({
            text: button.textContent.trim(),
            rect: button.getBoundingClientRect().toJSON(),
          })),
          inspector: document.querySelector('.inspector')?.outerHTML ?? null,
          errors: [...document.querySelectorAll('.error-notification')].map((node) => node.textContent.trim()),
        }))()`);
        throw new Error(`${error.message}\n${JSON.stringify({ detailsDiagnostics, runtimeEvents }, null, 2)}`);
      }
      await waitFor("document.querySelectorAll('.cell-menu[open]').length === 0");
      detailsVerified = true;
      await clickSelector(".inspector .icon-button");
      await waitFor("!document.querySelector('.inspector')");
    } else {
      await evaluate(`(() => {
        document.querySelectorAll('.cell-menu[open]').forEach((menu) => {
          menu.open = false;
        });
        return true;
      })()`);
      await waitFor("document.querySelectorAll('.cell-menu[open]').length === 0");
    }
  }
  await evaluate("document.querySelector(\".topbar [title='Settings']\").click(); true");
  await waitFor("document.querySelectorAll('.settings-nav-button').length === 4");
  settingsVerified = true;
  await evaluate(`(() => {
    const button = [...document.querySelectorAll('.settings-close, .settings-close-mobile')]
      .find((node) => getComputedStyle(node).display !== 'none');
    button?.click();
    return Boolean(button);
  })()`);
  await waitFor("!document.querySelector('.settings-window')");
}

if (mobile && (await evaluate("Boolean(document.querySelector('.inspector'))"))) {
  await clickSelector(".inspector .icon-button");
  await waitFor("!document.querySelector('.inspector')");
}
if (mobile && (await evaluate("document.querySelector('.sidebar')?.classList.contains('is-open')"))) {
  await evaluate("document.querySelector('.mobile-sidebar-button').click(); true");
  await waitFor("!document.querySelector('.sidebar').classList.contains('is-open')");
}
if (mobile) {
  await evaluate("new Promise((resolve) => setTimeout(() => resolve(true), 220))");
}

const bridgeProbe = probeBridge
  ? await evaluate(`(async () => {
      try {
        const started = performance.now();
        const value = await globalThis.__MoonBit__.symnote.bootstrap({ active_id: '' });
        const bootstrapMs = performance.now() - started;
        const simplifyStarted = performance.now();
        const simplify = await globalThis.__MoonBit__.symnote.simplify({
          source: 'x + x',
          parser: {
            relaxed: true,
            implicit_multiplication: true,
            caret_as_power: true,
          },
        });
        const simplifyMs = performance.now() - simplifyStarted;
        return {
          ok: true,
          value,
          simplify,
          bootstrapMs,
          simplifyMs,
          json: JSON.stringify(value),
        };
      } catch (error) {
        return {
          ok: false,
          name: error?.name,
          message: error?.message,
          value: String(error),
          json: (() => { try { return JSON.stringify(error); } catch { return null; } })(),
        };
      }
    })()`)
  : null;

const summary = await evaluate(`(() => ({
  title: document.title,
  notebookTitle: document.querySelector('.notebook-title-input')?.value ?? null,
  notebookCount: document.querySelectorAll('.notebook-row').length,
  cellCount: document.querySelectorAll('.notebook-cell').length,
  katexLoaded: typeof globalThis.katex === 'object',
  latexRendered: document.querySelectorAll('.latex-output .katex').length,
  inspectorOpen: Boolean(document.querySelector('.inspector')),
  settingsTabs: document.querySelectorAll('.settings-nav-button').length,
  newNotebookDisabled: document.querySelector('.new-notebook')?.disabled ?? null,
  runDisabled: document.querySelector('.run-button')?.disabled ?? null,
  draftValue: document.querySelector('#expression-input')?.value ?? null,
  saveState: document.querySelector('.status-right')?.textContent.trim() ?? null,
  bridge: {
    rootKeys: Object.keys(globalThis.__MoonBit__ ?? {}),
    coreKeys: Object.keys(globalThis.__MoonBit__?.core ?? {}),
    symnoteKeys: Object.keys(globalThis.__MoonBit__?.symnote ?? {}),
  },
  errors: [...document.querySelectorAll('.error-notification')].map((node) => node.textContent.trim()),
  viewport: { width: innerWidth, height: innerHeight },
  horizontalOverflow: document.documentElement.scrollWidth > innerWidth + 1,
  topbarOverflow: (() => {
    const node = document.querySelector('.topbar');
    return node ? node.scrollWidth > node.clientWidth + 1 : null;
  })(),
  mobileSidebarVisible: (() => {
    const node = document.querySelector('.mobile-sidebar-button');
    return node ? getComputedStyle(node).display !== 'none' : false;
  })(),
  sidebarGeometry: (() => {
    const node = document.querySelector('.sidebar');
    if (!node) return null;
    const rect = node.getBoundingClientRect();
    return {
      className: node.className,
      transform: getComputedStyle(node).transform,
      left: rect.left,
      right: rect.right,
      width: rect.width,
    };
  })(),
  openCellMenus: document.querySelectorAll('.cell-menu[open]').length,
  notificationOverlapsRun: (() => {
    const notification = document.querySelector('.notification');
    const run = document.querySelector('.run-button');
    if (!notification || !run) return false;
    const a = notification.getBoundingClientRect();
    const b = run.getBoundingClientRect();
    return a.left < b.right && a.right > b.left && a.top < b.bottom && a.bottom > b.top;
  })(),
  iconCount: document.querySelectorAll('.ui-icon[data-icon]').length,
  missingIcons: [...document.querySelectorAll('.ui-icon[data-icon]')]
    .filter((node) => getComputedStyle(node).webkitMaskImage === 'none')
    .map((node) => node.dataset.icon),
  composerDock: (() => {
    const dock = document.querySelector('.composer-dock');
    const main = document.querySelector('.notebook-main');
    const scroll = document.querySelector('.notebook-scroll');
    if (!dock || !main || !scroll) return null;
    const initialTop = dock.getBoundingClientRect().top;
    const previousScrollTop = scroll.scrollTop;
    scroll.scrollTop = scroll.scrollHeight;
    const scrolledTop = dock.getBoundingClientRect().top;
    scroll.scrollTop = previousScrollTop;
    return {
      outsideScroll: !scroll.contains(dock),
      bottomGap: Math.abs(main.getBoundingClientRect().bottom - dock.getBoundingClientRect().bottom),
      stableOnScroll: Math.abs(initialTop - scrolledTop) < 1,
      height: dock.getBoundingClientRect().height,
      shellBorderLeft: getComputedStyle(document.querySelector('.composer-shell')).borderLeftWidth,
      shellBorderRight: getComputedStyle(document.querySelector('.composer-shell')).borderRightWidth,
    };
  })(),
  notebookContract: {
    numberedLabels: document.querySelectorAll('.cell-label').length,
    composerModes: document.querySelectorAll('.composer-mode-button').length,
    cellActions: [...document.querySelectorAll('.cell-menu button')]
      .map((button) => button.textContent.trim()),
    markdownRenderer: typeof globalThis.SymNoteMarkdown?.render === 'function',
    modeButtons: [...document.querySelectorAll('.composer-mode-button')]
      .map((button) => ({
        title: button.title,
        className: button.className,
        type: button.type,
        rect: button.getBoundingClientRect().toJSON(),
      })),
  },
  clippedControls: [
    '.mobile-sidebar-button',
    ".topbar [title='Settings']",
    '.expression-editor',
    '.run-button',
  ].flatMap((selector) => {
    const node = document.querySelector(selector);
    if (!node || getComputedStyle(node).display === 'none') return [];
    const rect = node.getBoundingClientRect();
    const clipped = rect.left < -1 || rect.right > innerWidth + 1 ||
      rect.top < -1 || rect.bottom > innerHeight + 1;
    return clipped ? [{ selector, rect: rect.toJSON() }] : [];
  }),
}))()`);
summary.bridgeProbe = bridgeProbe;
summary.detailsAvailable = detailsAvailable;
summary.detailsVerified = detailsVerified;
summary.settingsVerified = settingsVerified;
summary.workspaceUnchanged = !workspaceFingerprint || (
  workspaceFingerprint.title === summary.notebookTitle &&
  workspaceFingerprint.notebooks === summary.notebookCount &&
  workspaceFingerprint.cells === summary.cellCount
);
summary.blockWorkflowVerified = blockWorkflowVerified;
summary.blockScreenshotPath = blocks ? blockScreenshotPath : null;

const screenshot = await command("Page.captureScreenshot", {
  format: "png",
  captureBeyondViewport: false,
});
await writeFile(screenshotPath, Buffer.from(screenshot.data, "base64"));
if (mobile) {
  await command("Emulation.clearDeviceMetricsOverride");
}
socket.close();

if (
  !summary.katexLoaded ||
  summary.errors.length > 0 ||
  summary.horizontalOverflow ||
  summary.topbarOverflow ||
  summary.missingIcons.length > 0 ||
  summary.notificationOverlapsRun ||
  !summary.composerDock?.outsideScroll ||
  !summary.composerDock?.stableOnScroll ||
  summary.composerDock?.bottomGap > 1 ||
  summary.composerDock?.shellBorderLeft !== '0px' ||
  summary.composerDock?.shellBorderRight !== '0px' ||
  summary.notebookContract.numberedLabels > 0 ||
  summary.notebookContract.composerModes !== 2 ||
  !summary.notebookContract.markdownRenderer ||
  (summary.cellCount > 0 && !summary.notebookContract.cellActions.includes('Edit')) ||
  (summary.cellCount > 0 && !summary.notebookContract.cellActions.includes('Delete')) ||
  summary.clippedControls.length > 0 ||
  (smoke && summary.detailsAvailable && !summary.detailsVerified) ||
  (smoke && !summary.settingsVerified) ||
  (smoke && !summary.workspaceUnchanged) ||
  (blocks && !summary.blockWorkflowVerified) ||
  (mobile && !summary.mobileSidebarVisible) ||
  (mobile && summary.sidebarGeometry?.right > 1) ||
  (smoke && summary.openCellMenus > 0)
) {
  throw new Error(`SymNote verification failed: ${JSON.stringify(summary)}`);
}

console.log(JSON.stringify({ ...summary, screenshotPath }, null, 2));
