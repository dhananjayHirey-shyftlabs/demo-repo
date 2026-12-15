const DURATIONS = { focus: 25 * 60, short: 5 * 60, long: 15 * 60 };

const clockEl = document.getElementById("clock");
const startBtn = document.getElementById("start");
const resetBtn = document.getElementById("reset");
const sessionsEl = document.getElementById("sessions");
const modeButtons = document.querySelectorAll(".modes button");

let mode = "focus";
let remaining = DURATIONS[mode];
let intervalId = null;
let sessions = 0;

function format(seconds) {
  const m = String(Math.floor(seconds / 60)).padStart(2, "0");
  const s = String(seconds % 60).padStart(2, "0");
  return `${m}:${s}`;
}

function render() {
  clockEl.textContent = format(remaining);
  document.title = `${format(remaining)} · Focus Timer`;
  startBtn.textContent = intervalId ? "Pause" : "Start";
}

function stop() {
  clearInterval(intervalId);
  intervalId = null;
}

function tick() {
  remaining -= 1;
  if (remaining <= 0) {
    stop();
    if (mode === "focus") {
      sessions += 1;
      sessionsEl.textContent = sessions;
    }
    // Every fourth focus session earns a long break.
    setMode(mode === "focus" ? (sessions % 4 === 0 ? "long" : "short") : "focus");
    return;
  }
  render();
}

function setMode(next) {
  stop();
  mode = next;
  remaining = DURATIONS[mode];
  document.documentElement.style.setProperty("--accent", `var(--${mode})`);
  modeButtons.forEach((btn) => btn.classList.toggle("active", btn.dataset.mode === mode));
  render();
}

startBtn.addEventListener("click", () => {
  if (intervalId) {
    stop();
  } else {
    intervalId = setInterval(tick, 1000);
  }
  render();
});

resetBtn.addEventListener("click", () => setMode(mode));
modeButtons.forEach((btn) => btn.addEventListener("click", () => setMode(btn.dataset.mode)));

render();
