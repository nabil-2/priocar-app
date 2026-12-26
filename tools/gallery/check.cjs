// Run against an HTTP(S) deployment. Compare every served file to this checkout
// and exercise actual desktop, touch and keyboard paths without API keys.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const path = require("node:path");
const { chromium } = require("playwright");

const base = new URL(process.argv[2] || "http://127.0.0.1:8080/");
assert.ok(base.pathname.endsWith("/") && !base.hash && !base.search);
const root = path.join(__dirname, "../../docs/gallery");
const client = base.protocol === "https:" ? require("node:https") : require("node:http");

async function files(dir = "") {
  const paths = [];
  for (const entry of await fs.readdir(path.join(root, dir), {withFileTypes: true})) {
    const name = dir + entry.name;
    if (entry.isDirectory()) paths.push(...await files(name + "/"));
    else {
      assert.ok(entry.isFile());
      assert.match(name, /\.(?:html|js|css|woff2|webp|png|jpg|svg|json|txt)$/);
      paths.push(name);
    }
  }
  return paths;
}

async function verifyFiles() {
  const paths = await files();
  assert.equal(paths.filter(p => /^media\/[^/]+\.webp$/.test(p)).length, 69);
  assert.ok(paths.includes("info/drive-capsule.png"));
  assert.equal(paths.filter(p => p.startsWith("info/") && p !== "info/drive-capsule.png").length, 13);
  assert.match(await fs.readFile(path.join(root,"index.html"),"utf8"), /href="info\/drive-capsule.png"/);
  for (const file of paths) {
    const local = await fs.readFile(path.join(root, file));
    const url = new URL(file === "index.html" ? "" : file, base);
    const response = await new Promise((resolve, reject) => {
      client.get(url, resolve).on("error", reject).setTimeout(20000, function () {
        this.destroy(new Error("Timed out fetching " + file));
      });
    });
    assert.equal(response.statusCode, 200, file);
    let offset = 0;
    for await (const chunk of response) {
      assert.ok(chunk.equals(local.subarray(offset, offset + chunk.length)), file);
      offset += chunk.length;
    }
    assert.equal(offset, local.length, file);
  }
  console.log("Matched", paths.length, "local files");
}

async function ready(page, id, mode) {
  await page.waitForFunction(([id, mode]) => {
    const layer = document.querySelector("#layers");
    const img = layer?.querySelector(".primary");
    return layer?.getAttribute("aria-busy") === "false" &&
      img?.src.endsWith("/" + id + "-" + mode + ".webp") &&
      img.naturalWidth === 1920 && img.naturalHeight === 1200;
  }, [id, mode]);
}

async function visit(browser, width) {
  const touch = width < 600;
  const page = await browser.newPage({
    viewport: {width, height: 900}, hasTouch: touch, isMobile: touch,
    reducedMotion: "reduce",
  });
  const errors = [];
  page.setDefaultTimeout(12000);
  page.on("pageerror", e => errors.push(e.message));
  page.on("console", e => { if (e.type() === "error") errors.push(e.text()); });
  page.on("request", r => {
    if (!r.url().startsWith(base.href)) errors.push("Off-site request " + new URL(r.url()).origin);
  });
  page.on("response", r => { if (r.status() >= 400) errors.push(r.url()); });
  const press = async selector => {
    const button = page.locator(selector);
    if (touch) await button.tap();
    else await button.click();
  };
  await page.goto(base.href);
  await ready(page, "st-georg", "night");
  for (const [question, ids] of [
    ["Wie blende ich Blitzer auf der Karte ein?", ["camera-browser", "camera-browser-night"]],
    ["Wo finde ich meine Fahrten?", ["trips", "trip-detail", "trip-comparison", "trip-departure"]],
  ]) {
    const section = page.locator("details").filter({hasText: question});
    await section.locator("summary").click();
    for (const id of ids) {
      const link = section.locator('a[href="info/' + id + '.png"]');
      assert(await link.isVisible());
      const size = await link.evaluate(async a => {
        const img = new Image();
        img.src = a.href;
        await img.decode();
        return [img.naturalWidth, img.naturalHeight];
      });
      assert.deepEqual(size, [720, 1440]);
    }
    await section.locator("summary").click();
  }
  await page.evaluate(() => window.scrollTo(0, 0));
  const count = new Set();
  for (const group of ["streets", "overview", "globe"]) {
    await press('[data-group="' + group + '"]');
    const ids = await page.locator("#locations a").evaluateAll(links => links.map(l => l.dataset.id));
    assert.equal(ids.length, {streets: 16, overview: 5, globe: 4}[group]);
    for (const id of ids) {
      await press('[data-id="' + id + '"]');
      const modes = await page.locator("#modes button:visible").evaluateAll(items => items.map(e => e.dataset.mode));
      for (const mode of modes) {
        await press('[data-mode="' + mode + '"]');
        await ready(page, id, mode);
        assert.equal(await page.locator('[aria-current=true]').getAttribute("data-id"), id);
        assert.equal(await page.locator('[data-mode="' + mode + '"]').getAttribute("aria-pressed"), "true");
        assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
        const thumb = page.locator('[data-id="' + id + '"] img');
        await thumb.evaluate(img => img.decode());
        assert.equal(await thumb.evaluate(img => img.naturalWidth), 320);
        count.add(id + "-" + mode);
      }
    }
  }
  assert.equal(count.size, 69);
  for (const [hash, name, left, right] of [
    ["#langenhorn/tag/vergleich", "langenhorn", "day", "night"],
    ["#rissen/ohne-3d/vergleich", "rissen", "flat", "day"],
    ["#globus/tag/vergleich", "globus", "day", "night"],
    ["#innenstadt/ohne-3d/vergleich", "innenstadt", "flat", "day"],
  ]) {
    await page.goto(base.href + hash);
    await ready(page, name, right);
    assert.ok((await page.locator(".secondary").getAttribute("src")).endsWith(name + "-" + left + ".webp"));
    await press("#enlarge");
    await page.locator("#large[open]").waitFor();
    const slider = page.locator("input[type=range]");
    await slider.press("Home");
    assert.equal(await slider.inputValue(), "0");
    await slider.press("End");
    assert.equal(await slider.inputValue(), "100");
    await page.keyboard.press("Escape");
    await page.locator("#large").waitFor({state: "hidden"});
    await press("#toggle");
    await page.locator(".compareTools").waitFor({state: "hidden"});
  }
  await page.goto(base.href + "#globus/nacht");
  await ready(page, "globus", "night");
  if (touch) {
    const client = await page.context().newCDPSession(page);
    const {x, y, width: w, height: h} = await page.locator(".stage").boundingBox();
    for (const [type, ratio] of [["touchStart", .75], ["touchMove", .46], ["touchMove", .2], ["touchEnd", 0]]) {
      const touchPoints = ratio ? [{x: Math.round(x + w * ratio), y: Math.round(y + h / 2)}] : [];
      await client.send("Input.dispatchTouchEvent", {type, touchPoints});
    }
  } else {
    await page.keyboard.press("ArrowRight");
  }
  await ready(page, "europa", "night");
  await press("#back");
  await ready(page, "globus", "night");
  await page.locator("#verteilung").evaluate(e => e.scrollIntoView());
  await page.locator("canvas:visible").waitFor();
  assert.equal(await page.locator("#quarter option").count(), 105);
  await press("#atlas");
  assert.notEqual(await page.locator("#quarter").inputValue(), "");
  await press("#reset");
  assert.equal(await page.textContent("#number"), "250.000");
  await page.selectOption("#borough", "Wandsbek");
  assert.equal(await page.textContent("#number"), "70.299");
  await page.selectOption("#borough", "Hamburg-Mitte");
  assert.equal(await page.textContent("#number"), "29.595");
  await page.selectOption("#quarter", "Neuwerk");
  assert.equal(await page.textContent("#number"), "0");
  assert.equal(await page.isVisible("#example"), false);
  await page.selectOption("#quarter", "St. Georg");
  assert.equal(await page.textContent("#number"), "979");
  await press("#example");
  await ready(page, "st-georg", "night");
  await page.locator("#verteilung").evaluate(e => e.scrollIntoView());
  await press("#example");
  assert.ok(await page.locator(".stage").evaluate(e => e.getBoundingClientRect().bottom > 0));
  const globe = page.locator('#instructions a[href="#globus/tag"]');
  await page.locator("#instructions details").nth(1).locator("summary").click();
  for (let visit = 0; visit < 2; visit++) {
    await globe.scrollIntoViewIfNeeded();
    await globe.click();
    await ready(page, "globus", "day");
    assert.ok(await page.locator(".stage").evaluate(e => e.getBoundingClientRect().bottom > 0));
  }
  await page.goto(base.href + "#anleitung");
  await page.locator(".phones img").first().evaluate(img => img.decode());
  assert.equal(await page.locator("#instructions details").count(), 8);
  assert.deepEqual(errors, []);
  console.log(width, "px passed", count.size, "plates, comparison, links, input and district coverage");
  await page.close();
}

async function features(browser, width, height = 900) {
  const page = await browser.newPage({ viewport: { width, height }, hasTouch: width < 600, isMobile: width < 600 });
  const errors = [];
  page.on("pageerror", e => errors.push(e.message));
  page.on("console", e => { if (e.type() === "error") errors.push(e.text()); });
  page.on("request", r => {
    if (new URL(r.url()).origin !== base.origin) errors.push(r.url());
  });
  page.on("response", r => { if (r.status() >= 400) errors.push(r.url()); });
  page.setDefaultTimeout(7500);
  await page.goto(base.href + "#funktion-auto");
  await page.waitForSelector("#funktion-auto:not([hidden])");
  await page.evaluate(() => document.fonts.ready);
  const links = page.locator(".tourTopics a");
  const count = await links.count();
  assert.ok(count >= 8);
  assert.equal(await page.locator(".tourPage").count(), count);
  assert.equal(await page.locator(".tourPage:visible").count(), 1);
  await page.waitForFunction(() => Math.abs(document.getElementById("funktionen").getBoundingClientRect().top) < 36, null, {timeout: 2000});
  assert.ok(await page.locator("#funktionen").evaluate(e => Math.abs(e.getBoundingClientRect().top) < 36));
  const select = page.locator(".tourTopics [aria-current]");
  assert.equal(await select.getAttribute("data-topic"), "auto");
  await links.first().focus();
  await page.keyboard.press("ArrowRight");
  assert.equal(await select.getAttribute("href"), await links.nth(1).getAttribute("href"));
  await page.locator(".flip button").first().click();
  assert.equal(await select.getAttribute("href"), await links.first().getAttribute("href"));
  await page.locator(".flip button").first().click();
  assert.equal(await select.getAttribute("href"), await links.last().getAttribute("href"));
  await page.locator(".flip button").last().click();
  for (let i = 0; i < count; ++i) {
    await links.nth(i).click();
    const id = await links.nth(i).getAttribute("href");
    assert.equal(new URL(page.url()).hash, id);
    assert.equal(await select.getAttribute("href"), id);
    assert.equal(await page.locator(".tourPage:visible").count(), 1);
    const images = page.locator(id + " a[data-big]");
    assert.equal(await images.count(), 2);
    for (let j = 0; j < 2; ++j) {
      const link = images.nth(j);
      const img = link.locator("img");
      await img.scrollIntoViewIfNeeded();
      const dims = await img.evaluate(async e => {
        await e.decode();
        return [e.naturalWidth, e.naturalHeight, +e.getAttribute("width"), +e.getAttribute("height"), !!e.alt];
      });
      assert.deepEqual(dims, [dims[2], dims[3], dims[2], dims[3], true]);
      if (i === 0 || id === "#funktion-auto") {
        await link.click();
        const dialog = page.locator(".tourZoom[open]");
        await dialog.waitFor();
        assert.equal(await dialog.locator("img").getAttribute("alt"), await img.getAttribute("alt"));
        assert.ok(await dialog.locator("img").evaluate(async e => { await e.decode(); return e.naturalWidth > 200; }));
        if (j === 0) await page.keyboard.press("Escape");
        else await dialog.locator("button").click();
        await dialog.waitFor({ state: "hidden" });
      }
    }
    const layout = await page.evaluate(() => [document.documentElement.clientWidth, document.documentElement.scrollWidth]);
    assert.ok(layout[1] <= layout[0], JSON.stringify({ width, id, layout }));
  }
  await page.goto(base.href + "#funktionen");
  await page.waitForSelector(".tourPage:first-child:not([hidden])");
  assert.deepEqual(errors, []);
  console.log(width, "px passed", count, "feature topics, screenshots, deep links, keyboard and zoom");
  await page.close();
}

async function run() {
  await verifyFiles();
  const browser = await chromium.launch({headless: true});
  try {
    for (const [width, height] of [[320,760], [390,840], [600,710], [768,980], [915,412], [1440,970]]) {
      await features(browser, width, height);
    }
    for (const width of [1440, 390]) await visit(browser, width);
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
