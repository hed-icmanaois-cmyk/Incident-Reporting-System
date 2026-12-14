// Adds a preview + "Remove" control under every <input type="file"> in the app.
// Works for forms that are re-rendered later (a MutationObserver enhances new inputs).
import { app } from "./helpers.js";

const size = n => n >= 1048576 ? (n / 1048576).toFixed(1) + " MB" : Math.max(1, Math.round(n / 1024)) + " KB";

function sync(inp) {
  const box = inp._chip;
  if (inp._url) { URL.revokeObjectURL(inp._url); inp._url = null; }
  box.replaceChildren();
  const f = inp.files && inp.files[0];
  box.hidden = !f;
  if (!f) return;

  if (f.type.startsWith("image/")) {
    inp._url = URL.createObjectURL(f);
    const img = document.createElement("img");
    img.className = "thumb";
    img.alt = "Preview of " + f.name;
    img.src = inp._url;
    box.append(img);
  }
  const txt = document.createElement("span");
  txt.textContent = `${f.name} · ${size(f.size)}`;
  txt.title = f.name;
  const rm = document.createElement("button");
  rm.type = "button";
  rm.className = "sec";
  rm.textContent = "Remove";
  rm.setAttribute("aria-label", "Remove selected file " + f.name);
  rm.onclick = e => {
    e.preventDefault();
    inp.value = "";
    sync(inp);
    inp.focus();
  };
  box.append(txt, rm);
}

function enhance(inp) {
  if (inp._chip) return;
  const box = document.createElement("div");
  box.className = "file-chip";
  box.hidden = true;
  inp._chip = box;
  inp.insertAdjacentElement("afterend", box);
  inp.addEventListener("change", () => sync(inp));
}

const scan = () => app().querySelectorAll('input[type="file"]').forEach(enhance);

new MutationObserver(scan).observe(app(), { childList: true, subtree: true });
// form.reset() clears the files without a change event
app().addEventListener("reset", () => setTimeout(() => app().querySelectorAll('input[type="file"]').forEach(i => i._chip && sync(i)), 0), true);
scan();
