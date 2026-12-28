// What the window shows and what its buttons do.
(() => {
  const { Pad, NAMES } = window.Core;
  const desktop = window.desktop; // provided by preload.js inside the app
  const demo = !desktop || desktop.demo;
  const $ = (id) => document.getElementById(id);
  const choices = [...document.querySelectorAll(".segmented button")];
  const pretend = demo ? new DemoLink(8) : null;
  // Demo backups are pretend data and are not kept
  const store = demo ? { save() {} } : { save: (name, bytes) => desktop.saveBackup(name, bytes) };

  const state = { info: null, message: "", busy: false, progress: null, choice: 0 };

  function render() {
    const { info, busy, message, progress, choice } = state;
    const current = info && NAMES[info.value];
    $("headline").textContent = busy ? message : !info ? "No Controller"
      : current ? `Your controller is set to ${current}.` : "Unknown Setting";
    $("detail").textContent = busy ? "Keep this window open until it finishes."
      : !info || message ? message : `Battery ${info.volts.toFixed(2)} V${info.charging ? ", charging" : ""}`;
    $("progress").hidden = progress === null;
    $("progress").value = progress ?? 0;
    for (const button of choices) {
      const selected = Number(button.dataset.value) === choice;
      button.setAttribute("aria-pressed", selected);
      button.disabled = busy;
      if (selected) {
        $("pad").src = `assets/${button.dataset.img}.png`;
        $("pad").alt = `${button.textContent} controller`;
      }
    }
    $("write").disabled = busy || !info || info.value === choice;
    $("check").disabled = $("backups").disabled = busy;
  }

  /** Runs one job with a fresh connection, then reads the controller again. */
  async function run(working, job) {
    Object.assign(state, { busy: true, message: working });
    render();
    let link = null, result = "";
    try {
      link = demo ? pretend : await window.HIDLink.open();
      const pad = new Pad(link, store, (progress) => {
        state.progress = progress;
        desktop?.setWriting(true); // the window cannot be closed from here on
        render();
      });
      result = (await job(pad)) ?? "";
      state.info = await pad.info();
    } catch (error) {
      result = error.message;
      state.info = null;
    } finally {
      await link?.close?.().catch(() => {});
      desktop?.setWriting(false);
      Object.assign(state, { busy: false, progress: null, message: result });
      render();
    }
  }

  const check = () => run("Looking for your controller…", async () => "");

  for (const button of choices) {
    button.addEventListener("click", () => {
      state.choice = Number(button.dataset.value);
      render();
    });
  }
  $("check").addEventListener("click", check);
  $("write").addEventListener("click", () => {
    $("confirm-title").textContent = `Write “${NAMES[state.choice]}” to your controller?`;
    $("confirm").returnValue = "cancel";
    $("confirm").showModal();
  });
  $("confirm").addEventListener("close", () => {
    if ($("confirm").returnValue !== "write") return;
    const value = state.choice;
    run("Backing up, writing and verifying. Do not touch the controller…", (pad) => pad.set(value));
  });

  const menu = (open) => {
    $("menu").hidden = !open;
    $("backups").setAttribute("aria-expanded", open);
  };
  $("backups").addEventListener("click", (event) => {
    event.stopPropagation();
    menu($("menu").hidden);
  });
  document.addEventListener("click", () => menu(false));
  document.addEventListener("keydown", (event) => event.key === "Escape" && menu(false));
  $("show-backups").addEventListener("click", () => desktop?.showBackups());
  $("repair").addEventListener("click", async () => {
    const image = await desktop?.chooseBackup();
    if (image) run("Repairing. Do not touch the controller…", (pad) => pad.restore(image));
  });

  $("demo-badge").hidden = !demo;
  check();
})();
