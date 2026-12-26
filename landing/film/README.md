# The film on mitlist.me

One table, one evening, one move of the camera, 53 seconds, no sound. It ends where it begins, so it loops.
Every screen is the real app, filmed on a throwaway mitlist with a made-up household. Only the table is drawn.

## Scenes

| From | Scene |
|---|---|
| 0:00 | **Paper.** The last word of a shopping list is being written. The camera follows, then shows the whole list. |
| 0:05 | **Scan.** Lea's phone comes over the paper, reads it line by line, and the seven things are on the list. |
| 0:13 | **Week.** Jonas looks at the week's dinners and taps "Shop for this week". What is missing drops in on Lea's phone. |
| 0:21 | **Shop.** Two phones, one list. Jonas ticks the butter and it turns up on Lea's phone in his orange. The rest goes the same way, orange and blue. |
| 0:33 | **Split.** All done. "Split it", and Money counts up to what Jonas is owed. |
| 0:40 | **Turns.** Mira ticks off the bins. Next is Jonas. |
| 0:45 | **Home.** The whole table, the card with the squirrel, the name and the line, and back to the paper. |

There are two cuts of the same film: 16:9, and 4:5 for phones, where the camera goes closer.

## How it is made

| File | What it does |
|---|---|
| `stage.sh` | `up` starts the throwaway mitlist (the released image and a Postgres, on their own network), `seed` fills it, `down` removes all of it |
| `seed.mjs`, `settle.sql`, `api.mjs` | the household: Mira, Jonas, Sam and Lea, their lists, dinners, expenses and chores |
| `phone.mjs` | drives the app at 390 wide and 3x, and holds its clock, so its own animations are kept at 60 pictures a second |
| `plates.mjs` | the takes, in order |
| `pen.py`, `strokes.json` | a handwriting font turned into pen strokes in writing order |
| `paper.js`, `table.js` | the cloth, the sheet, the ink and the light, drawn with WebGL |
| `photo.html` | the photo of the paper that the app is given, and really reads |
| `film.html` | the edit: `seek(t)` draws second `t` and depends on nothing else |
| `render.mjs`, `encode.sh` | stills, the master and the files for the page |

```sh
export WORK=/mnt/data/mitlist-work/film OUT=$WORK STAGE=$WORK/stage/stage.json
./stage.sh up && ./stage.sh seed
node render.mjs photo                 # stage/list.jpg
node plates.mjs                       # seq/ and presses.json, about 15 minutes, 3 GB
node render.mjs stills 0.5,2,5.9,6.1  # look before rendering
./encode.sh film-2 && ./encode.sh film-2 tall   # masters and files in $WORK/out, about 25 minutes each
./stage.sh down
```

Needs Node 22, Chromium, ffmpeg with SVT-AV1 and x264, and Docker. Film again from a fresh `seed`: each scene uses up what the one before left.

## Putting it on the page

The four videos are not in git (the two pictures are). Copy them into `landing/public/film/` before `npm run build`, and they are in `dist`:

```sh
cp $WORK/out/film-2.av1.mp4 $WORK/out/film-2.mp4 $WORK/out/film-2-tall.av1.mp4 $WORK/out/film-2-tall.mp4 landing/public/film/
```

Without them the page shows the picture and no player. A new cut gets a new number (`film-2`, in `src/data/film.ts`), because browsers keep the files for a long time. When a cut changes its times, change `starts` there too.

Cloudflare Pages takes files up to 25 MB. Safari only plays a video from a server that answers part requests: after publishing, `curl -s -o /dev/null -w '%{http_code}' -H 'Range: bytes=0-1' https://mitlist.me/film/film-2.mp4` has to say 206.

## Credits

- Handwriting: "Nothing You Could Do" by Kimberly Geswein, SIL Open Font License 1.1.
- Cloth, paper, light and phones are drawn by the scripts here. No photos, no stock, no real people.
