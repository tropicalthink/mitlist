import { hands, penLine, penTick } from "../data/pen";
import { basket, still, wait, whenSeen, type Line } from "./basket";
import { find, loadWords, readAmount, type Thing } from "./words";

export function startList(root: HTMLElement) {
  const words = JSON.parse(root.dataset.words!);
  const list = root.querySelector<HTMLElement>("[data-lines]")!;
  const form = root.querySelector<HTMLFormElement>("[data-add]")!;
  const input = form.querySelector("input")!;
  const picks = form.querySelector<HTMLElement>('[role="listbox"]')!;
  const left = root.querySelector<HTMLElement>("[data-left]")!;
  const say = root.querySelector<HTMLElement>("[data-say]")!;
  const lineTemplate = root.querySelector<HTMLTemplateElement>("[data-line-template]")!;
  const pickTemplate = root.querySelector<HTMLTemplateElement>("[data-pick-template]")!;
  const rows = new Map<Line, HTMLElement>();
  const land = getComputedStyle(root).getPropertyValue("--land");
  const spring = { duration: parseFloat(land), easing: land.slice(land.indexOf(" ") + 1) };

  /** The line through a name, in the hand of whoever ticked it. */
  const strike = (row: HTMLElement, by: number) => {
    const name = row.querySelector<HTMLElement>("[data-name]")!;
    const width = Math.round(name.getBoundingClientRect().width);
    const pen = penLine(hands[by % hands.length], width, 14);
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("viewBox", `0 0 ${width} 14`);
    svg.setAttribute("width", String(width));
    svg.setAttribute("aria-hidden", "true");
    svg.style.setProperty("--pen", pen.easing);
    const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
    path.setAttribute("d", pen.ink);
    svg.append(path);
    row.querySelector(".line__name svg")?.remove();
    name.after(svg);
    row.className = row.className.replace(/ink-\d/, `ink-${by}`);
    row.querySelector(".line__tick")!.setAttribute("d", penTick(hands[by % hands.length], 26).ink);
    svg.getBoundingClientRect();
  };
  const count = () => {
    const open = basket.lines.filter((line) => !line.ticked).length;
    left.textContent = open ? words.left.replace("{n}", open) : words.done;
  };
  const listen = (row: HTMLElement, line: Line) => {
    rows.set(line, row);
    const box = row.querySelector("input")!;
    if (box.checked) strike(row, Number(row.className.match(/ink-(\d)/)?.[1] ?? 0));
    box.addEventListener("change", () => {
      if (box.checked) strike(row, 0);
      basket.tick(line, box.checked);
    });
  };
  /** Keeps a line in sight inside the list, never moving the page. */
  const show = (row: HTMLElement) => list.scrollTo({ top: row.offsetTop - list.offsetTop - list.clientHeight + row.offsetHeight + 1, behavior: still.matches ? "auto" : "smooth" });
  const glow = (row: HTMLElement) => row.animate([{ backgroundColor: "color-mix(in srgb, var(--solid) 22%, transparent)" }, { backgroundColor: "transparent" }], { duration: 1100, easing: "ease-out" });

  // What stands on the page already.
  list.querySelectorAll<HTMLElement>("[data-line]").forEach((row) => {
    const line: Line = { id: row.dataset.line, name: row.querySelector("[data-name]")!.textContent!, glyph: row.querySelector("[data-glyph]")!.textContent!, kind: "", amount: row.querySelector("[data-amount]")!.textContent!, mine: false, ticked: row.querySelector("input")!.checked };
    basket.lines.push(line);
    listen(row, line);
  });

  basket.hear(({ kind, line, by }) => {
    if (kind === "added") {
      const row = (lineTemplate.content.cloneNode(true) as DocumentFragment).querySelector<HTMLElement>("li")!;
      row.querySelector("[data-name]")!.textContent = line.name;
      row.querySelector("[data-glyph]")!.textContent = line.glyph;
      row.querySelector("[data-amount]")!.textContent = line.amount;
      list.append(row);
      listen(row, line);
      show(row);
      if (!still.matches) row.animate([{ transform: "translateY(-22px)", opacity: 0 }, { opacity: 1, offset: 0.3 }, { transform: "none", opacity: 1 }], spring);
      glow(row);
    } else if (kind === "removed") {
      const row = rows.get(line);
      rows.delete(line);
      if (!row) return;
      if (still.matches) row.remove();
      else row.animate([{ height: `${row.offsetHeight}px`, opacity: 1 }, { height: 0, opacity: 0 }], { duration: 200, easing: "cubic-bezier(0.4, 0, 0.2, 1)" }).finished.then(() => row.remove());
    } else {
      const row = rows.get(line);
      if (row && row.querySelector("input")!.checked !== line.ticked) {
        if (line.ticked) strike(row, by);
        row.querySelector("input")!.checked = line.ticked;
      }
    }
    count();
  });

  // The add line.
  let offered: Array<{ thing: Thing; amount: string }> = [];
  let at = 0;
  const point = (index: number) => {
    at = index;
    [...picks.children].forEach((pick, i) => pick.setAttribute("aria-selected", String(i === at)));
    if (offered.length) input.setAttribute("aria-activedescendant", `live-pick-${at}`);
    else input.removeAttribute("aria-activedescendant");
  };
  const close = () => {
    offered = [];
    picks.hidden = true;
    input.setAttribute("aria-expanded", "false");
    input.removeAttribute("aria-activedescendant");
  };
  const offer = (things: Array<{ thing: Thing; amount: string; note?: string }>) => {
    offered = things;
    picks.replaceChildren(...things.map(({ thing, amount, note }, i) => {
      const pick = (pickTemplate.content.cloneNode(true) as DocumentFragment).querySelector<HTMLElement>("li")!;
      pick.id = `live-pick-${i}`;
      pick.children[0].textContent = thing.glyph;
      pick.children[1].textContent = note === "typed" ? words.asTyped.replace("{name}", thing.name) : thing.name;
      pick.children[2].textContent = amount || (basket.has(thing) && note !== "typed" ? words.onIt : "");
      return pick;
    }));
    picks.hidden = !things.length;
    input.setAttribute("aria-expanded", String(!!things.length));
    point(0);
  };
  const capital = (text: string) => text.charAt(0).toLocaleUpperCase(words.language) + text.slice(1);
  const read = (text: string) => {
    const { words: name, amount } = readAmount(text);
    const { found, exact } = find(name);
    const asTyped: Thing = { name: capital(name), glyph: "·", kind: "" };
    return { things: found.map((thing) => ({ thing, amount })), exact, asTyped: { thing: asTyped, amount, note: "typed" } };
  };
  const suggest = () => {
    const text = input.value.split(/[,;]/).pop()!.trim();
    if (!text) return close();
    const { things, exact, asTyped } = read(text);
    offer(exact ? things : [...things, asTyped].slice(0, 5));
  };
  const put = (thing: Thing, amount: string) => {
    const there = basket.has(thing);
    if (!there) {
      basket.add(thing, { amount, mine: true });
      say.textContent = words.added.replace("{name}", thing.name);
      return;
    }
    const row = rows.get(there)!;
    if (amount) row.querySelector("[data-amount]")!.textContent = there.amount = amount;
    basket.tick(there, false);
    say.textContent = `${there.name}: ${words.onIt}`;
    show(row);
    glow(row);
  };
  const submit = (index = at) => {
    const parts = input.value.split(/[,;]/).map((part) => part.trim()).filter(Boolean);
    if (!parts.length) return;
    const last = offered[index];
    parts.slice(0, -1).forEach((part) => {
      const { things, asTyped } = read(part);
      const { thing, amount } = things[0] ?? asTyped;
      put(thing, amount);
    });
    const { things, asTyped } = read(parts[parts.length - 1]);
    const { thing, amount } = last ?? things[0] ?? asTyped;
    put(thing, amount);
    input.value = "";
    close();
  };

  // The words come when a hand comes near, not before.
  ["pointerenter", "pointerdown", "focusin"].forEach((sign) => root.addEventListener(sign, () => loadWords(words.language), { once: true }));
  input.addEventListener("input", suggest);
  input.addEventListener("focus", () => { loadWords(words.language).then(() => { if (input.value && document.activeElement === input) suggest(); }); });
  input.addEventListener("blur", () => close());
  input.addEventListener("keydown", (event) => {
    if (event.key === "Escape") { if (offered.length) close(); else input.value = ""; }
    if (!offered.length || (event.key !== "ArrowDown" && event.key !== "ArrowUp")) return;
    event.preventDefault();
    point((at + (event.key === "ArrowDown" ? 1 : offered.length - 1)) % offered.length);
  });
  form.addEventListener("submit", (event) => { event.preventDefault(); submit(); });
  // The press must not take the keyboard away from the field.
  picks.addEventListener("pointerdown", (event) => event.preventDefault());
  picks.addEventListener("click", (event) => {
    const index = [...picks.children].indexOf((event.target as HTMLElement).closest("li")!);
    if (index >= 0) submit(index);
  });
  // A pasted list becomes its lines.
  input.addEventListener("paste", (event) => {
    const text = event.clipboardData?.getData("text") ?? "";
    if (!text.includes("\n")) return;
    event.preventDefault();
    loadWords(words.language).then(() => {
      input.value = text.split(/\n+/).map((part) => part.replace(/^[\s\-–•*[\]]+/, "").trim()).filter(Boolean).slice(0, 20).join(", ");
      submit();
    });
  });

  // Once, for whoever only looks: something is typed, and Lea ticks the bread.
  let alone = !still.matches;
  const stop = () => {
    if (!alone) return;
    alone = false;
    if (document.activeElement !== input || input.dataset.byItself) { input.value = ""; close(); }
    delete input.dataset.byItself;
  };
  root.addEventListener("pointerdown", stop, { once: true });
  root.addEventListener("focusin", stop, { once: true });
  whenSeen(root, async () => {
    if (still.matches || basket.has(words.typed)) return;
    await wait(1300);
    input.dataset.byItself = "yes";
    const name = words.typed.name.toLocaleLowerCase(words.language);
    for (let i = 1; i <= Math.ceil(name.length * 0.55); i++) {
      if (!alone) return;
      input.value = name.slice(0, i);
      if (i > 1) offer([{ thing: words.typed, amount: "" }]);
      await wait(name[i - 1] === " " ? 190 : 95 + (i % 3) * 28);
    }
    await wait(520);
    if (!alone) return;
    input.value = "";
    close();
    if (!basket.has(words.typed)) basket.add(words.typed);
    await wait(1500);
    if (!alone) return;
    const bread = basket.lines.find((line) => line.id === "bread");
    if (bread) basket.tick(bread, true, 3);
    alone = false;
  }, 0.35);
  count();
}
