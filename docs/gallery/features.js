const tour = document.querySelector(".features");
const bar = tour.querySelector(".tourTopics");
const links = [...bar.querySelectorAll("a[data-topic]")];
const pages = links.map(link => document.getElementById(link.hash.slice(1)));
const flip = tour.querySelector(".flip");
const zoom = tour.querySelector(".tourZoom");
let current = 0;

function show(index) {
  current = (index + links.length) % links.length;
  for (const [i, link] of links.entries()) {
    pages[i].hidden = i !== current;
    if (i === current) link.setAttribute("aria-current", "location");
    else link.removeAttribute("aria-current");
  }
  const link = links[current];
  bar.scrollLeft = link.offsetLeft - (bar.clientWidth - link.offsetWidth) / 2;
}

function readHash() {
  const match = links.findIndex(link => link.hash === location.hash);
  if (match >= 0) {
    show(match);
    tour.scrollIntoView();
  } else if (location.hash === "#funktionen") {
    show(0);
  }
}

function select(index) {
  show(index);
  history.replaceState(history.state, "", links[current].hash);
}

for (const [i, link] of links.entries()) {
  link.addEventListener("click", event => {
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
    event.preventDefault();
    select(i);
  });
}
flip.hidden = false;
flip.firstElementChild.addEventListener("click", () => select(current - 1));
flip.lastElementChild.addEventListener("click", () => select(current + 1));
tour.addEventListener("keydown", event => {
  if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey || zoom.open) return;
  if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return;
  event.preventDefault();
  const from = links.indexOf(event.target);
  select((from === -1 ? current : from) + (event.key === "ArrowRight" ? 1 : -1));
  if (!flip.contains(event.target)) links[current].focus({ preventScroll: true });
});

if (zoom.showModal) {
  for (const link of tour.querySelectorAll("a[data-big]")) {
    link.addEventListener("click", event => {
      if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
      event.preventDefault();
      const image = zoom.querySelector("img");
      image.alt = link.querySelector("img").alt;
      image.src = link.href;
      zoom.showModal();
    });
  }
  zoom.querySelector("button").addEventListener("click", () => zoom.close());
  zoom.addEventListener("click", event => {
    if (event.target === zoom) zoom.close();
  });
}

window.addEventListener("hashchange", readHash);
window.addEventListener("resize", () => show(current));
show(0);
readHash();
// The browser may scroll to a deep-linked article after the first layout.
// Include its topic controls once the fonts and page assets are ready.
window.addEventListener("load", () => {
  const hash = location.hash;
  document.fonts.ready.then(() => requestAnimationFrame(() => {
    if (location.hash === hash && hash.startsWith("#funktion-")) readHash();
  }));
}, { once: true });
