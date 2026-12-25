import { images, urlFor } from "./scenes.js";

const get = id => document.getElementById(id);
const number = value => value.toLocaleString("de-DE");
const names = values => [...new Set(values)].sort((a, b) => a.localeCompare(b, "de"));
const total = wards => wards.reduce((n, ward) => n + ward.points.length / 2, 0);

function options(select, initial, items, selected) {
  select.replaceChildren(new Option(initial, ""), ...items.map(name => new Option(name, name)));
  select.value = items.includes(selected) ? selected : "";
  select.disabled = false;
}

function prepare(ward) {
  const box = [Infinity, Infinity, -Infinity, -Infinity];
  for (const match of ward.outline.matchAll(/(-?\d+),(-?\d+)/g)) {
    const x = Number(match[1]), y = Number(match[2]);
    box[0] = Math.min(box[0], x);
    box[1] = Math.min(box[1], y);
    box[2] = Math.max(box[2], x);
    box[3] = Math.max(box[3], y);
  }
  return { ...ward, box, path: new Path2D(ward.outline) };
}

function interactive(rows) {
  const canvas = get("atlas");
  const ctx = canvas.getContext("2d");
  const wards = rows.map(prepare);
  const city = wards.filter(ward => ward.outline);
  const borough = get("borough"), quarter = get("quarter");
  const boroughs = names(wards.map(w => w.borough));
  const hover = get("hover");
  let active = city;
  if (!ctx || total(wards) !== 250000 || city.length !== 103 || boroughs.length !== 7) {
    throw new Error("Unvollständige Kartendaten");
  }
  options(borough, "Ganz Hamburg", boroughs);

  function draw() {
    // Use the physical canvas size for crisp outlines and dots. Cap both
    // dimensions and only paint again after a resize or selection.
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const width = Math.min(1800, Math.round(canvas.clientWidth * dpr));
    if (width <= 0) return;
    const height = Math.round(width / 1.14);
    canvas.width = width;
    canvas.height = height;
    const x0 = Math.min(...active.map(w => w.box[0]));
    const y0 = Math.min(...active.map(w => w.box[1]));
    const x1 = Math.max(...active.map(w => w.box[2]));
    const y1 = Math.max(...active.map(w => w.box[3]));
    const scale = 0.9 * Math.min(width / (x1 - x0), height / (y1 - y0));
    const dx = (width - (x0 + x1) * scale) / 2;
    const dy = (height - (y0 + y1) * scale) / 2;
    ctx.setTransform(scale, 0, 0, scale, dx, dy);
    for (const w of city) {
      const shown = active.includes(w);
      ctx.fillStyle = shown ? "#203650" : "#18283c";
      ctx.strokeStyle = shown ? "#446281" : "#263951";
      ctx.lineWidth = dpr * 0.68 / scale;
      ctx.fill(w.path, "evenodd");
      ctx.stroke(w.path);
    }
    ctx.resetTransform();
    const dot = Math.max(1.25, Math.min(3.6 * dpr, dpr * 0.69 + scale * 29));
    ctx.fillStyle = "#ffca7c";
    ctx.globalAlpha = active.length === city.length ? 0.79 : 0.92;
    for (const w of active) {
      for (let i = 0; i < w.points.length; i += 2) {
        const x = dx + scale * w.points[i], y = dy + scale * w.points[i + 1];
        ctx.fillRect(x - dot / 2, y - dot / 2, dot, dot);
      }
    }
    ctx.globalAlpha = 1;
    ctx.setTransform(scale, 0, 0, scale, dx, dy);
    if (active.length === 1) {
      ctx.lineWidth = 1.6 * dpr / scale;
      ctx.strokeStyle = "#a9d8ff";
      ctx.stroke(active[0].path);
    }
  }

  function select(area, name) {
    const available = wards.filter(w => !area || w.borough === area);
    borough.value = area;
    options(quarter, "Alle Stadtteile", names(available.map(w => w.name)), name);
    const selected = available.filter(w => !name || w.name === name);
    active = selected.filter(w => w.outline);
    const offMap = !active.length;
    if (offMap) active = city;
    const count = total(selected);
    get("number").textContent = number(count);
    get("unit").textContent = "zusätzliche Gebäude " + (offMap ? "auf Neuwerk · außerhalb der Karte" : "in " + (name || area || "Hamburg"));
    get("reset").disabled = !area && !name;
    const photo = images.find(p => p.group === "streets" && selected.some(w => w.name === p.title));
    get("example").hidden = !photo;
    if (photo) {
      get("example").href = urlFor(photo.id, "night", false);
      get("example").textContent = photo.title + " ansehen";
    }
    hover.hidden = true;
    canvas.setAttribute("aria-label", offMap ? "Neuwerk liegt außerhalb der Karte. Übersicht des Hamburger Festlands." :
      number(count) + " Modellstandorte in " + (name || area || "Hamburg"));
    draw();
  }

  function hit(event) {
    const box = canvas.getBoundingClientRect();
    const x = (event.clientX - box.left) * canvas.width / box.width;
    const y = (event.clientY - box.top) * canvas.height / box.height;
    const local = new DOMPoint(x, y).matrixTransform(ctx.getTransform().inverse());
    return city.find(({box: [x0, y0, x1, y1], path}) =>
      local.x >= x0 && local.x <= x1 && local.y >= y0 && local.y <= y1 &&
      ctx.isPointInPath(path, x, y, "evenodd"));
  }
  canvas.hidden = false;
  select("", "");
  get("fallback").hidden = true;
  borough.addEventListener("change", () => select(borough.value, ""));
  quarter.addEventListener("change", () => {
    const w = wards.find(item => item.name === quarter.value);
    select(w?.borough ?? borough.value, quarter.value);
  });
  get("reset").addEventListener("click", () => select("", ""));
  canvas.addEventListener("pointermove", e => {
    if (e.pointerType === "touch") return;
    const w = hit(e);
    hover.hidden = !w;
    canvas.style.cursor = w ? "pointer" : "default";
    if (w) hover.textContent = w.name + " · " + number(w.points.length / 2);
  });
  canvas.addEventListener("pointerleave", () => { hover.hidden = true; });
  canvas.addEventListener("click", e => {
    const w = hit(e);
    if (w) select(w.borough, w.name === quarter.value ? "" : w.name);
  });
  new ResizeObserver(draw).observe(canvas);
}

export function startAtlas() {
  const section = get("verteilung");
  async function load() {
    try {
      const response = await fetch("stadtteile.json");
      if (!response.ok) throw new Error("Karte nicht verfügbar");
      interactive(await response.json());
    } catch {
      get("atlas").hidden = true;
      get("fallback").hidden = false;
      section.querySelector(".selectors").hidden = true;
      section.querySelector(".areaLinks").hidden = true;
      section.querySelector(".areaCopy > p").textContent =
        "Die Übersicht zeigt die Anzahl der Modelle in jedem 500-Meter-Quadrat. Öffne sie für eine größere Ansicht.";
    }
  }
  if (!("IntersectionObserver" in window)) {
    load();
    return;
  }
  const observer = new IntersectionObserver(entries => {
    if (entries.some(item => item.isIntersecting)) {
      observer.disconnect();
      load();
    }
  }, { rootMargin: "500px" });
  observer.observe(section);
}
