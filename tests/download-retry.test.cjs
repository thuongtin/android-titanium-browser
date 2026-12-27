// Run with node tests/download-retry.test.cjs /path/to/patched/extension/src
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const test = require("node:test");
const read = name => fs.readFileSync(path.join(process.argv[2], name), "utf8");
const url = "https://example.test/file";
const noop = { addListener() {} };

function worker() {
  const calls = { created: [], downloads: 0, erased: 0 };
  const chrome = {
    tabs: {
      query: async () => [{ id: 1 }],
      update: async () => { throw Error("no manager"); },
      create: async tab => calls.created.push(tab),
      getCurrent: async () => ({ id: 2 }),
    },
    runtime: {
      onInstalled: noop, onStartup: noop, getURL: file => file,
      onMessage: { addListener(fn) { calls.message = fn; } },
      sendMessage: msg => new Promise(resolve => {
        assert.equal(calls.message(msg, { tab: { id: 2 } }, resolve), true);
      }),
    },
    downloads: {
      onCreated: { addListener(fn) { calls.createdDownload = fn; } },
      cancel: async () => {},
      search: async () => [{ state: "interrupted" }],
      erase: async () => calls.erased++,
      download: async () => { calls.downloads++; throw Error("no space"); },
    },
    contextMenus: { onClicked: noop }, storage: { onChanged: noop },
    i18n: { getUILanguage: () => "vi-VN" },
  };
  vm.runInNewContext(read("background.js"), {
    chrome, URL, navigator: {}, importScripts() {}, logEvent() {},
    fileExtension: () => "", urlBasename: () => "file",
    buildIntentUrl: () => "intent:test",
    getSettings: async () => ({
      packageName: "manager", enabled: true, skipExtensions: "", handoffMode: "auto",
    }),
  });
  return { chrome, calls, start: () => calls.createdDownload({ url, id: 9 }) };
}

function page(chrome, hash) {
  const nodes = {};
  for (const [, id] of read("send.html").matchAll(/id="([^"]+)"/g)) {
    nodes[id] = { addEventListener(event, fn) { this[event] = fn; } };
  }
  vm.runInNewContext(read("send.js"), {
    chrome, location: { hash }, document: { getElementById: id => nodes[id] },
    window: { close() { nodes.closed = true; } },
  });
  return nodes;
}

test("failed automatic handoff and failed retry leave a usable recovery page", async () => {
  const { chrome, calls, start } = worker();
  await start();
  assert.equal(calls.created.length, 1);
  assert.equal(calls.downloads, 1);
  const nodes = page(chrome, "#" + calls.created[0].url.split("#")[1]);
  assert.equal(nodes.send.hidden, true);
  assert.equal(nodes.hint.hidden, false);
  assert.equal(nodes.fallback.textContent, "Tải bằng trình duyệt");
  await Promise.all([nodes.fallback.click(), nodes.fallback.click()]);
  assert.equal(calls.downloads, 2);
  assert.equal(nodes.closed, undefined);
  assert.equal(nodes.hint.hidden, false);
  assert.equal(nodes.fallback.disabled, false);
  chrome.downloads.download = async () => 42;
  await nodes.fallback.click();
  assert.equal(nodes.closed, true);
  await calls.createdDownload({ id: 42, url });
  assert.equal(calls.erased, 1);
});

test("manual handoff shows a failure and locks both buttons until success", async () => {
  const { chrome, calls } = worker();
  chrome.i18n.getUILanguage = () => "en";
  const nodes = page(chrome, "#" + encodeURIComponent(JSON.stringify({ url, intent: "intent:test" })));
  assert.equal(nodes.fallback.textContent, "Download in browser");
  await nodes.send.click();
  assert.equal(nodes.hint.hidden, false);
  assert.equal(nodes.closed, undefined);
  chrome.tabs.update = async () => {};
  await Promise.all([nodes.send.click(), nodes.fallback.click()]);
  assert.equal(calls.downloads, 0);
  assert.equal(nodes.closed, true);
});

test("completed original and successful fallback never initiate another transfer", async () => {
  const { chrome, start, calls } = worker();
  chrome.downloads.search = async () => [{ state: "complete" }];
  await start();
  assert.equal(calls.downloads, 0);
  assert.equal(calls.erased, 0);
  const second = worker();
  second.chrome.downloads.download = async () => 11;
  await second.start();
  assert.equal(second.calls.created.length, 0);
  assert.equal(second.calls.erased, 1);
});

test("unknown cancellation state offers manual recovery without automatic retry", async () => {
  const { chrome, calls, start } = worker();
  chrome.downloads.search = async () => { throw Error("search failed"); };
  await start();
  assert.equal(calls.downloads, 0);
  assert.equal(calls.erased, 0);
  assert.equal(calls.created.length, 1);
});

test("if no recovery tab can open the original history entry remains", async () => {
  const { chrome, calls, start } = worker();
  chrome.tabs.create = async () => { throw Error("no tab"); };
  await assert.rejects(start(), /no tab/);
  assert.equal(calls.erased, 0);
});
