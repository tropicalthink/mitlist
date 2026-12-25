import { hands, penLine, penTick } from "../data/pen";
import { basket, still, wait, whenSeen, type Line } from "./basket";

/** The receipt: whoever shares a line pays for it, and nobody pays a cent twice. */
export function startReceipt(root: HTMLElement) {
  const { language, share } = JSON.parse(root.dataset.words!);
  const list = root.querySelector<HTMLElement>("[data-receipt-lines]")!;
  const template = root.querySelector<HTMLTemplateElement>("[data-receipt-template]")!;
  const owed = [...root.querySelectorAll<HTMLElement>("[data-owed]")];
  const euro = new Intl.NumberFormat(language, { style: "currency", currency: "EUR" });
  const plain = new Intl.NumberFormat(language, { minimumFractionDigits: 2, maximumFractionDigits: 2 });

  const write = (element: Element | null, text: string) => {
    if (!element || element.textContent === text) return;
    element.textContent = text;
    if (!still.matches) element.animate([{ opacity: 0.2, transform: "translateY(.22em)" }, { opacity: 1, transform: "none" }], { duration: 240, easing: "cubic-bezier(0.25, 1, 0.5, 1)" });
  };
  const sum = () => {
    const shares = owed.map(() => 0);
    let total = 0;
    list.querySelectorAll<HTMLElement>("[data-cents]").forEach((line) => {
      const cents = Number(line.dataset.cents);
      const who = [...line.querySelectorAll("input")].flatMap((box, i) => (box.checked ? [i] : []));
      total += cents;
      who.forEach((person, place) => (shares[person] += Math.floor(cents / who.length) + (place < cents % who.length ? 1 : 0)));
    });
    owed.forEach((element, i) => write(element, euro.format(shares[i] / 100)));
    write(root.querySelector("[data-receipt-total]"), euro.format(total / 100));
    write(document.querySelector("[data-week-sum]"), euro.format(total / 100));
  };
  root.addEventListener("change", (event) => {
    const boxes = [...(event.target as HTMLElement).closest(".bought")!.querySelectorAll("input")];
    // Somebody has to pay for it: with the last one gone it is everyone's again.
    if (!boxes.some((box) => box.checked)) boxes.forEach((box) => (box.checked = true));
    sum();
  });
  // Browsers put back what was ticked before a reload.
  sum();

  // What the visitor put on the list above has been bought too.
  const cents: Record<string, number> = { dairy: 189, bakery: 249, beverages: 329, fish: 799, frozen: 349, household: 295, meat: 649, "personal care": 379, pantry: 149, produce: 129, snacks: 199, spreads: 319 };
  const extra = new Map<Line, HTMLElement>();
  basket.hear(({ kind, line }) => {
    if (kind === "removed") { extra.get(line)?.remove(); extra.delete(line); return sum(); }
    if (kind !== "added" || !line.mine) return;
    const row = (template.content.cloneNode(true) as DocumentFragment).querySelector<HTMLElement>("li")!;
    const price = (cents[line.kind] ?? 199) + ([...line.name].reduce((sum, letter) => sum + letter.charCodeAt(0), 0) % 6) * 20;
    row.dataset.cents = String(price);
    row.querySelector("[data-name-text]")!.textContent = line.name;
    row.querySelector("[data-glyph]")!.textContent = line.glyph;
    row.querySelector("[data-price]")!.textContent = plain.format(price / 100);
    row.querySelectorAll("input").forEach((box) => box.setAttribute("aria-label", share.replace("{person}", box.dataset.person!).replace("{name}", line.name)));
    list.append(row);
    extra.set(line, row);
    // A receipt stays a receipt: the last three things are enough.
    if (extra.size > 3) { const [first] = extra.keys(); extra.get(first)!.remove(); extra.delete(first); }
    list.querySelectorAll<HTMLElement>(".bought").forEach((it, i) => it.style.setProperty("--at", String(i)));
    sum();
  });

  if (still.matches) return;
  root.dataset.state = "paper";
  whenSeen(root, async () => {
    root.dataset.state = "read";
    await wait(1700);
    root.dataset.state = "done";
  }, 0.45);
}

/** The bins: a tick is struck through, then the turn, the ring and the colour move on. */
export function startBins(root: HTMLElement) {
  const words = JSON.parse(root.dataset.words!);
  const field = root.closest<HTMLElement>(".field")!;
  const box = root.querySelector("input")!;
  const chore = root.querySelector<HTMLElement>("[data-chore]")!;
  const name = root.querySelector<HTMLElement>("[data-chore-name]")!;
  const turns = [...root.querySelectorAll<HTMLElement>(".turn")];
  const day = new Intl.DateTimeFormat(words.language, { weekday: "long", day: "numeric", month: "short" });
  const when = new Date();
  when.setDate(when.getDate() + ((4 - when.getDay() + 7) % 7));
  let on = words.first as number;
  let moving = false;
  let turned = 0;
  const wheel = root.querySelector<HTMLElement>("[data-turns]")!;
  const who = root.querySelector<HTMLElement>("[data-chore-who]")!;

  const say = () => {
    root.querySelector("[data-chore-day]")!.textContent = day.format(when);
  };
  const strike = () => {
    name.querySelectorAll("svg").forEach((line) => line.remove());
    // One stroke for each line the words take, one after the other.
    const words = document.createRange();
    words.selectNodeContents(name);
    const box = name.parentElement!.getBoundingClientRect();
    [...words.getClientRects()].forEach((line, i) => {
      const pen = penLine(hands[on], Math.round(line.width), 18);
      name.insertAdjacentHTML("beforeend", `<svg viewBox="0 0 ${Math.round(line.width)} 18" width="${Math.round(line.width)}" aria-hidden="true" style="--stroke:${pen.easing};left:${line.left - box.left}px;top:${line.top - box.top + line.height / 2}px;transition-delay:${190 + i * 300}ms"><path d="${pen.ink}"/></svg>`);
    });
    root.querySelector(".chore__tick")!.setAttribute("d", penTick(hands[on], 26).ink);
    name.getBoundingClientRect();
  };
  box.checked = false;
  say();
  strike();
  box.addEventListener("change", async () => {
    if (moving) { box.checked = true; return; }
    moving = true;
    if (on === words.first) document.querySelector("[data-week-bins]")?.classList.add("is-done");
    await wait(still.matches ? 500 : 950);
    turns[on].classList.remove("is-on");
    on = (on + 1) % turns.length;
    when.setDate(when.getDate() + 7);
    turns[on].classList.add("is-on");
    wheel.style.setProperty("--spin", `${++turned * 90}deg`);
    who.textContent = words.people[on];
    if (!still.matches) who.animate([{ opacity: 0, transform: "translateY(.4em)" }, { opacity: 1, transform: "none" }], { duration: 420, easing: "cubic-bezier(0.25, 1, 0.5, 1)" });
    field.className = field.className.replace(/ink-\d/, `ink-${on}`);
    root.querySelector("[data-chore-say]")!.textContent = words.ticked.replace("{person}", words.people[on]);
    if (!still.matches) await chore.animate([{ transform: "none", opacity: 1 }, { transform: "translateY(-14px)", opacity: 0 }], { duration: 160, easing: "cubic-bezier(0.4, 0, 0.2, 1)" }).finished;
    box.checked = false;
    say();
    strike();
    if (!still.matches) chore.animate([{ transform: "translateY(16px)", opacity: 0 }, { transform: "none", opacity: 1 }], { duration: 420, easing: "cubic-bezier(0.25, 1, 0.5, 1)" });
    moving = false;
  });
}

/** The week: its dinners' shopping flies onto the list, and back off it. */
export function startWeek(root: HTMLElement) {
  const words = JSON.parse(root.dataset.words!);
  const shelf = root.querySelector<HTMLElement>("[data-shelf]")!;
  const count = root.querySelector<HTMLElement>("[data-week-count]")!;
  const button = root.querySelector<HTMLButtonElement>("[data-week-shop]")!;
  const shown = new Map<Line, HTMLElement>();
  let bought: Line[] = [];

  const picture = (line: Line) => {
    const item = document.createElement("span");
    item.className = "item";
    item.textContent = line.glyph;
    shown.set(line, item);
    shelf.append(item);
    return item;
  };
  const say = () => (count.textContent = words.onList.replace("{n}", basket.lines.filter((line) => !line.ticked).length));
  shelf.replaceChildren();
  basket.lines.filter((line) => !line.ticked).forEach(picture);
  say();
  basket.hear(({ kind, line }) => {
    const gone = kind === "removed" || (kind === "ticked" && line.ticked);
    if (gone) { shown.get(line)?.remove(); shown.delete(line); } else if (!shown.has(line)) picture(line);
    say();
  });

  button.addEventListener("click", () => {
    if (bought.length) {
      bought.forEach((line) => basket.remove(line));
      bought = [];
    } else {
      const sources = [...root.querySelectorAll<HTMLElement>("[data-buy]")];
      const flights = sources.map((source) => {
        const thing = { id: source.dataset.buy, name: source.dataset.buyName!, glyph: source.textContent!, kind: "" };
        const there = basket.has(thing);
        if (there?.ticked) basket.tick(there, false);
        const line = there ?? basket.add(thing);
        if (!there) bought.push(line);
        return { source, line, from: source.getBoundingClientRect() };
      });
      if (!still.matches) flights.forEach(({ source, line, from }, i) => {
        const to = shown.get(line)!.getBoundingClientRect();
        const flyer = source.cloneNode(true) as HTMLElement;
        const size = parseFloat(getComputedStyle(source).fontSize);
        Object.assign(flyer.style, { position: "fixed", left: `${from.left}px`, top: `${from.top}px`, zIndex: "5", pointerEvents: "none", fontSize: `${size}px`, color: "var(--text)", transformOrigin: "0 0" });
        document.body.append(flyer);
        const wait = i * 45;
        const [x, y, scale] = [to.left - from.left, to.top - from.top, to.height / from.height];
        // It lifts, then falls onto the list along a curve.
        flyer.animate([
          { transform: "none", offset: 0 },
          { transform: `translate(${x * 0.18}px, ${Math.min(-14, y * 0.02 - 14)}px) scale(1.15)`, offset: 0.28, easing: "cubic-bezier(.5, 0, .3, 1)" },
          { transform: `translate(${x}px, ${y}px) scale(${scale})`, offset: 1 },
        ], { duration: 760, delay: wait, fill: "both", easing: "cubic-bezier(0.25, 1, 0.5, 1)" }).finished.then(() => flyer.remove());
        shown.get(line)!.animate([{ opacity: 0 }, { opacity: 0, offset: 0.98 }, { opacity: 1 }], { duration: 760, delay: wait, fill: "backwards" });
      });
    }
    root.classList.toggle("is-bought", bought.length > 0);
    button.textContent = bought.length ? words.undo : words.shop;
  });
}

/** The closing row: everyone moves in when it is seen, and the plus brings one more home each press. */
export function startClosing(root: HTMLElement) {
  const add = root.querySelector<HTMLButtonElement>("button")!;
  const said = root.querySelector<HTMLElement>("[data-closing-count]")!;
  const later: Array<{ initials: string; ink: string }> = JSON.parse(root.dataset.later!);
  const settle: { ms: number; easing: string } = JSON.parse(root.dataset.spring!);
  const faces = () => [...root.querySelectorAll<HTMLElement>(".face")];
  const first = faces()[0];
  // After the ones with a name, one dark circle counts who else came.
  const named = faces().length - 1 + later.length;
  let home = faces().length - 1;
  let count: HTMLElement | null = null;

  const move = (face: HTMLElement, frames: Keyframe[]) => {
    try {
      face.animate(frames, { duration: settle.ms, easing: settle.easing });
    } catch {
      // A browser without linear() easings.
      face.animate(frames, { duration: 360, easing: "cubic-bezier(0.25, 1, 0.5, 1)" });
    }
  };

  add.addEventListener("click", () => {
    if (home >= 99) return;
    const was = new Map(faces().map((face) => [face, face.getBoundingClientRect()]));
    const next = later.shift();
    let came: HTMLElement | null = null;
    if (next || !count) {
      // A copy of a face keeps the page's own styles on it.
      came = first.cloneNode(false) as HTMLElement;
      came.removeAttribute("style");
      came.className = next ? `face ${next.ink}` : "face face--count";
      if (next) came.textContent = next.initials;
      else count = came;
      root.insertBefore(came, add);
    }
    home += 1;
    if (count) count.textContent = `+${home - named}`;
    root.style.setProperty("--n", String(faces().length));
    said.textContent = root.dataset.people!.replace("{n}", String(home));
    if (still.matches) return;

    // Everyone makes room from where they stood; whoever is new comes out of the plus.
    faces().forEach((face) => face.getAnimations().forEach((running) => running.cancel()));
    const plus = was.get(add)!;
    faces().forEach((face) => {
      const now = face.getBoundingClientRect();
      const old = was.get(face) ?? plus;
      const x = old.left + old.width / 2 - now.left - now.width / 2;
      const y = old.top + old.height / 2 - now.top - now.height / 2;
      const scale = old.width / now.width;
      if (face === came) move(face, [{ transform: `translate(${x}px, ${y}px) scale(${scale * 0.6})`, opacity: 0 }, { opacity: 1, offset: 0.3 }, { transform: "none", opacity: 1 }]);
      else if (face === count && !came) move(face, [{ transform: "scale(.86)" }, { transform: "none" }]);
      else if (Math.abs(x) > 0.5 || Math.abs(y) > 0.5 || Math.abs(scale - 1) > 0.01) move(face, [{ transform: `translate(${x}px, ${y}px) scale(${scale})` }, { transform: "none" }]);
    });
  });

  if (still.matches) return;
  root.dataset.state = "out";
  whenSeen(root, () => (root.dataset.state = "in"), 0.4);
}
