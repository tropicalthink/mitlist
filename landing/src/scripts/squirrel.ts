// The hero's squirrel starts acting when the page has nothing more urgent to do. Until then, and for anyone
// who asked for less motion, the still drawing stays: same square, same pose, so nothing moves when it starts.
//
// Left alone it plays its trick every now and then, with nobody touching it. On a small screen it rests
// between two rounds (data-rests, brand/tools/stage.js), so a slow phone's processor does too; with Save-Data
// it is not fetched until it is touched.
export function startSquirrel(root: HTMLElement) {
  if (matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  const begin = async () => {
    const stage = root.querySelector<HTMLElement>("#stage");
    if (!stage || "acting" in root.dataset) return;
    root.dataset.acting = "soon";
    const { sheets, act } = await import("./squirrel-stage.js");
    stage.innerHTML = sheets;
    if (matchMedia("(max-width: 640px)").matches) stage.dataset.rests = "";
    act();
    root.dataset.acting = "";
  };
  const saves = (navigator as { connection?: { saveData?: boolean } }).connection?.saveData;
  if (saves) root.addEventListener("pointerdown", begin, { once: true });
  else if ("requestIdleCallback" in window) requestIdleCallback(begin, { timeout: 3000 });
  else setTimeout(begin, 800);
}
