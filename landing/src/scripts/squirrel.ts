// The hero's squirrel starts acting when the page has nothing more urgent to do. Until then, and for anyone
// who asked for less motion, the still drawing stays: same square, same pose, so nothing moves when it starts.
//
// On a small screen it stays still until it is touched: acting keeps a slow phone's processor busy for as
// long as the squirrel is on the screen, and the first screen there is the list people came to try.
export function startSquirrel(root: HTMLElement) {
  if (matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  const begin = async () => {
    const stage = root.querySelector<HTMLElement>("#stage");
    if (!stage || "acting" in root.dataset) return;
    const { sheets, act } = await import("./squirrel-stage.js");
    stage.innerHTML = sheets;
    act();
    root.dataset.acting = "";
  };
  if (matchMedia("(max-width: 640px)").matches) root.addEventListener("pointerdown", begin, { once: true });
  else if ("requestIdleCallback" in window) requestIdleCallback(begin, { timeout: 3000 });
  else setTimeout(begin, 800);
}
