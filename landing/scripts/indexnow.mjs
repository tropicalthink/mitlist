// Tells Bing (and through it DuckDuckGo and Ecosia), Yandex and others which pages
// changed, after a publish (indexnow.org). The key is public by design: the file of
// the same name in public/ shows that the sender owns the site. Google does not take part.
//   npm run indexnow
const origin = "https://mitlist.me";
const key = "e9371e4e5bf4d1a350a5bdb2f8ae3b60";
const sitemap = await (await fetch(`${origin}/sitemap.xml`)).text();
const urlList = [...sitemap.matchAll(/<loc>([^<]+)<\/loc>/g)].map((match) => match[1]);
const answer = await fetch("https://api.indexnow.org/indexnow", {
  method: "POST",
  headers: { "Content-Type": "application/json; charset=utf-8" },
  body: JSON.stringify({ host: "mitlist.me", key, keyLocation: `${origin}/${key}.txt`, urlList }),
});
console.log(`${urlList.length} pages sent, answer ${answer.status}`);
if (!answer.ok) process.exit(1);
