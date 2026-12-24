import { still } from "./basket";

/** Plays while at least half of it is in view. A pause by the visitor stays paused. */
export function startFilm(root: HTMLElement) {
  const later = root.querySelector("noscript");
  const picture = () => later?.insertAdjacentHTML("afterend", later.textContent ?? "");
  if (document.readyState === "complete") picture(); else addEventListener("load", picture, { once: true });

  const video = root.querySelector("video"), bar = root.querySelector<HTMLElement>(".film__bar");
  if (!video || !bar) return;
  const words = JSON.parse(root.dataset.film!) as { play: string; pause: string };
  const button = bar.querySelector<HTMLButtonElement>("[data-film-play]")!, full = bar.querySelector<HTMLButtonElement>("[data-film-full]")!;
  const chapters = [...bar.querySelectorAll<HTMLButtonElement>("[data-at]")].map((button) => ({ button, at: Number(button.dataset.at), to: Number(button.dataset.to) }));
  const saving = (navigator as { connection?: { saveData?: boolean } }).connection?.saveData === true;
  /** What the visitor asked for; until then it plays by itself. */
  let wanted: boolean | undefined, inView = false, frame = 0;

  const fits = document.fullscreenEnabled || "webkitEnterFullscreen" in video;
  full.style.visibility = fits ? "" : "hidden";
  bar.hidden = false;

  const show = () => {
    const now = video.currentTime;
    for (const { button, at, to } of chapters) {
      button.style.setProperty("--done", String(Math.min(1, Math.max(0, (now - at) / (to - at)))));
      if (now >= at && now < to) button.setAttribute("aria-current", "true"); else button.removeAttribute("aria-current");
    }
  };
  const follow = () => { show(); frame = video.paused ? 0 : requestAnimationFrame(follow); };
  const update = () => {
    const play = wanted ?? (!still.matches && !saving);
    if (play && inView) video.play().catch(() => {});
    else if (!document.fullscreenElement) video.pause();
  };
  const state = () => {
    root.toggleAttribute("data-playing", !video.paused);
    button.setAttribute("aria-label", video.paused ? words.play : words.pause);
    if (!frame) follow();
  };
  // The picture stays until there is a moving one to put over it.
  video.addEventListener("playing", () => root.setAttribute("data-shown", ""));
  video.addEventListener("seeked", () => { root.setAttribute("data-shown", ""); show(); });
  video.addEventListener("play", state);
  video.addEventListener("pause", state);
  // None of the files can be had: the picture alone is left.
  video.querySelector("source:last-of-type")?.addEventListener("error", () => { bar.hidden = true; });

  const toggle = () => { wanted = video.paused; inView = true; update(); };
  button.addEventListener("click", toggle);
  video.addEventListener("click", toggle);
  for (const { button, at } of chapters) button.addEventListener("click", () => {
    const go = () => { video.currentTime = at; };
    wanted = true; inView = true;
    if (video.readyState) go(); else video.addEventListener("loadedmetadata", go, { once: true });
    update();
  });
  full.addEventListener("click", () => {
    wanted = true; inView = true; update();
    if (document.fullscreenEnabled) video.requestFullscreen().catch(() => {});
    else (video as unknown as { webkitEnterFullscreen(): void }).webkitEnterFullscreen();
  });
  new IntersectionObserver(([entry]) => { inView = entry.isIntersecting; update(); }, { threshold: 0.5 }).observe(video);
  still.addEventListener("change", update);
}
