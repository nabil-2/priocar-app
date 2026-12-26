import { images, scenes, modeLabels, slugs, source, urlFor } from "./scenes.js";
import { startAtlas } from "./map.js";

const get = id => document.getElementById(id);
const viewer = get("viewer");
const layers = get("layers");
const tools = viewer.querySelector(".compareTools");
const slider = tools.querySelector("input");
const list = get("locations");
const dialog = get("large");
const notices = viewer.querySelector(".notice");
const matches = group => images.filter(p => p.group === group);
let current, mode, comparison, request = 0, messageTimer;

function flash(message) {
  clearTimeout(messageTimer);
  notices.textContent = message;
  notices.hidden = false;
  messageTimer = setTimeout(() => { notices.hidden = true; }, 2500);
}

function photo(view, style, name) {
  const img = new Image(1920, 1200);
  img.className = name;
  img.alt = view.title + " · " + modeLabels[style] + ". " + view.text;
  img.src = source(view.id, style);
  return img;
}

function position() {
  viewer.style.setProperty("--split", slider.value + "%");
  slider.setAttribute("aria-valuetext", get("leftMode").textContent + " " + slider.value + " Prozent");
}

async function loadPicture() {
  const token = ++request;
  const isFlat = mode === "flat";
  const right = comparison ? (isFlat ? "day" : "night") : mode;
  const left = isFlat ? "flat" : "day";
  const frames = [photo(current, right, "primary")];
  if (comparison) frames.push(photo(current, left, "secondary"));

  layers.setAttribute("aria-busy", "true");
  get("loadError").hidden = true;
  try {
    await Promise.all(frames.map(img => img.decode()));
    if (token !== request) return;
    layers.replaceChildren(...frames);
    tools.hidden = !comparison;
    get("leftMode").textContent = modeLabels[left];
    get("rightMode").textContent = modeLabels[right];
    slider.setAttribute("aria-label", "Trennlinie zwischen " + modeLabels[left] + " und " + modeLabels[right]);
    position();
  } catch {
    if (token !== request) return;
    layers.replaceChildren();
    tools.hidden = true;
    get("loadError").hidden = false;
  } finally {
    if (token === request) layers.setAttribute("aria-busy", "false");
  }
}

function listed(view) {
  const a = document.createElement("a");
  a.className = "place";
  a.dataset.id = view.id;
  const img = new Image(320, 200);
  img.alt = "";
  img.loading = "lazy";
  const label = document.createElement("span");
  const title = document.createElement("b");
  title.textContent = view.title;
  const region = document.createElement("small");
  region.textContent = view.region;
  label.append(title, region);
  a.append(img, label);
  a.addEventListener("click", event => {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    choose(view);
  });
  return a;
}

function reveal(a) {
  // Scroll only the image list, never the entire document.
  for (const [edge, size, scroll] of [["Top", "Height", "scrollTop"], ["Left", "Width", "scrollLeft"]]) {
    const start = a["offset" + edge] - list[scroll];
    const end = start + a["offset" + size] - list["client" + size];
    if (start < 0) list[scroll] += start;
    else if (end > 0) list[scroll] += end;
  }
}

function choose(view, style = mode, compare = comparison, updateURL = true) {
  const changedGroup = current?.group !== view.group;
  if (compare !== comparison) slider.value = 50;
  current = view;
  mode = style === "flat" && !view.hasFlat ? "day" : style;
  comparison = compare;
  const label = comparison ? (mode === "flat" ? "Ohne 3D und Tag" : "Tag und Nacht") : modeLabels[mode];
  const title = view.title + " · " + label;
  document.title = title + " | PrioCar";
  get("heading").textContent = view.group === "globe" ? "Die Erde im Blick" :
    view.group === "overview" ? "Hamburg von oben" : "Hamburg in 3D";
  get("place").textContent = view.title;
  get("summary").textContent = view.text;
  get("counter").textContent = String(view.index + 1).padStart(2, "0") + " / " +
    String(scenes[view.group].length).padStart(2, "0");
  get("original").href = source(view.id, mode);
  get("original").setAttribute("aria-label", "Originalbild öffnen · " + modeLabels[mode]);
  for (const b of get("modes").children) {
    b.hidden = b.dataset.mode === "flat" && !view.hasFlat;
    b.setAttribute("aria-pressed", String(b.dataset.mode === mode));
  }
  for (const b of get("groups").children) {
    b.setAttribute("aria-pressed", String(b.dataset.group === view.group));
  }
  get("toggle").setAttribute("aria-pressed", String(compare));
  get("toggle").title = compare ? "Vergleich beenden" :
    mode === "flat" ? "Ohne 3D und mit 3D vergleichen" : "Tag und Nacht vergleichen";
  get("toggle").setAttribute("aria-label", get("toggle").title);
  if (changedGroup) list.replaceChildren(...matches(view.group).map(listed));
  for (const a of list.children) {
    const item = images.find(p => p.id === a.dataset.id);
    const previewMode = mode === "flat" && !item.hasFlat ? "day" : mode;
    const url = "media/small/" + item.id + "-" + previewMode + ".webp";
    a.href = urlFor(item.id, previewMode, comparison);
    if (a.firstChild.getAttribute("src") !== url) a.firstChild.src = url;
    a.setAttribute("aria-current", String(item === current));
  }
  reveal(list.children[view.index]);
  if (updateURL) history.replaceState(null, "", urlFor(view.id, mode, comparison));
  loadPicture();
}

function step(offset) {
  const items = matches(current.group);
  choose(items[(current.index + offset + items.length) % items.length]);
}

function route() {
  const [id, style, compare] = location.hash.slice(1).split("/");
  const view = images.find(p => p.id === id);
  if (view) {
    choose(view, Object.keys(slugs).find(k => slugs[k] === style) || "night", compare === "vergleich", false);
    if (get("ansichten").getBoundingClientRect().top < 0) get("ansichten").scrollIntoView();
  } else if (!current) choose(images[0], "night", false, false);
}

function expand() {
  if (dialog.open) {
    dialog.close();
    return;
  }
  dialog.append(viewer);
  get("enlarge").title = "Vollbild schließen";
  get("enlarge").setAttribute("aria-label", "Vollbild schließen");
  get("enlarge").firstElementChild.firstElementChild.setAttribute("href", "#close");
  dialog.showModal();
  get("enlarge").focus({preventScroll: true});
}

dialog.addEventListener("close", () => {
  get("home").append(viewer);
  get("enlarge").title = "Vollbild";
  get("enlarge").setAttribute("aria-label", "Vollbild");
  get("enlarge").firstElementChild.firstElementChild.setAttribute("href", "#expand");
  get("enlarge").focus({preventScroll: true});
  reveal(list.children[current.index]);
});

for (const b of get("groups").children) {
  b.addEventListener("click", () => {
    if (current.group !== b.dataset.group) choose(matches(b.dataset.group)[0]);
  });
}
for (const b of get("modes").children) {
  b.addEventListener("click", () => {
    // When comparing, choosing a side returns to that single image.
    choose(current, b.dataset.mode, false);
  });
}
slider.addEventListener("input", position);
get("retry").addEventListener("click", loadPicture);
get("enlarge").addEventListener("click", expand);
get("back").addEventListener("click", () => step(-1));
get("forward").addEventListener("click", () => step(1));
get("toggle").addEventListener("click", () => choose(current, mode, !comparison));
get("copy").addEventListener("click", async () => {
  const link = new URL(urlFor(current.id, mode, comparison), location.href).href;
  try {
    await navigator.clipboard.writeText(link);
    flash("Direktlink kopiert");
  } catch {
    window.prompt("Direktlink kopieren", link);
  }
});
document.addEventListener("keydown", event => {
  if (event.altKey || event.metaKey || event.ctrlKey || event.shiftKey) return;
  if (event.target.closest("input,select,textarea,summary,.features,[contenteditable]")) return;
  const rect = viewer.getBoundingClientRect();
  if (!dialog.open && (rect.top >= innerHeight || rect.bottom < 100)) return;
  if (event.key === "ArrowRight" || event.key === "ArrowLeft") {
    event.preventDefault();
    step(event.key === "ArrowRight" ? 1 : -1);
  }
});
let start;
const stage = viewer.querySelector(".stage");
stage.addEventListener("pointerdown", e => {
  if (comparison || e.pointerType === "mouse" || e.target.closest("button")) return;
  start = e.isPrimary ? e : null;
});
stage.addEventListener("pointercancel", () => { start = null; });
// A horizontal swipe belongs to the viewer. Otherwise Chromium may treat
// the next tap as a request to stop flinging. Allow vertical scroll and zoom.
stage.addEventListener("touchmove", e => {
  if (!start || !e.cancelable || e.touches.length !== 1) return;
  const finger = e.touches[0];
  if (Math.abs(finger.clientX - start.clientX) > Math.max(12, 2 * Math.abs(finger.clientY - start.clientY))) {
    e.preventDefault();
  }
}, {passive: false});
stage.addEventListener("pointerup", e => {
  if (!start || e.pointerId !== start.pointerId) return;
  const dx = e.clientX - start.clientX;
  const dy = e.clientY - start.clientY;
  start = null;
  if (Math.abs(dx) > Math.max(40, 2 * Math.abs(dy))) step(dx > 0 ? -1 : 1);
});
window.addEventListener("hashchange", route);
// A scene URL isn't the ID of an element. If the hash is unchanged, the
// browser neither scrolls nor emits hashchange when following it again.
for (const link of document.querySelectorAll('#example, #instructions a[href^="#"]')) {
  link.addEventListener("click", event => {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey || link.hash !== location.hash) return;
    event.preventDefault();
    route();
  });
}
route();
startAtlas();
