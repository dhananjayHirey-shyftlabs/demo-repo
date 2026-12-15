const SWATCH_COUNT = 5;

const paletteEl = document.getElementById("palette");
const generateBtn = document.getElementById("generate");
const toastEl = document.getElementById("toast");

function randomHex() {
  return "#" + Math.floor(Math.random() * 0xffffff).toString(16).padStart(6, "0");
}

// Pick dark or light text so the hex label stays readable on its swatch.
function textColorFor(hex) {
  const r = parseInt(hex.slice(1, 3), 16);
  const g = parseInt(hex.slice(3, 5), 16);
  const b = parseInt(hex.slice(5, 7), 16);
  const luminance = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
  return luminance > 0.55 ? "#22252d" : "#ffffff";
}

let toastTimer;
function showToast(message) {
  toastEl.textContent = message;
  toastEl.classList.add("show");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toastEl.classList.remove("show"), 1500);
}

async function copyColor(hex) {
  try {
    await navigator.clipboard.writeText(hex);
    showToast(`Copied ${hex}`);
  } catch {
    showToast(`Could not copy ${hex}`);
  }
}

function renderPalette() {
  paletteEl.replaceChildren();
  for (let i = 0; i < SWATCH_COUNT; i += 1) {
    const hex = randomHex();
    const swatch = document.createElement("button");
    swatch.type = "button";
    swatch.className = "swatch";
    swatch.style.background = hex;
    swatch.style.color = textColorFor(hex);
    swatch.textContent = hex.toUpperCase();
    swatch.setAttribute("aria-label", `Copy color ${hex}`);
    swatch.addEventListener("click", () => copyColor(hex));
    paletteEl.appendChild(swatch);
  }
}

generateBtn.addEventListener("click", renderPalette);
document.addEventListener("keydown", (event) => {
  if (event.code === "Space" && event.target === document.body) {
    event.preventDefault();
    renderPalette();
  }
});

renderPalette();
