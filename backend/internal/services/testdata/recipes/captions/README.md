# Recipe captions (plan 062)

Recipes written as free text: TikTok captions, YouTube descriptions and recipes pasted from a message, in en, de, fr, es and nl, each with hand-checked gold. `TestRecipeCaptionCorpus` (`../../../recipe_caption_corpus_test.go`) reads each text with `ParseRecipeText`, scores it with the page corpus's scorer and holds every score at or above `floors.json`. Raise a floor when the reader gets better; never lower one.

- `corpus.json`: id, lang, kind (`tiktok`, `youtube`, `paste`), origin, url, and for a YouTube description the video's `title` (YouTube gives the title apart from the description).
- `text/<id>.txt`: the text as posted. Other people's words, so not in the repo (D-45): it lives with the corpus in `RECIPE_CORPUS_DIR/captions/text/` (`../README.md`), and the test skips without it.
- `gold/<id>.json`: same shape and rules as `../README.md`.
- Ids ending in an even number are the holdout.

Origin. TikTok's oEmbed no longer returns the caption (checked on 28 posts from the server, 2026-12-11: the answer has no `title`, `author_name` or `thumbnail_url`), and YouTube descriptions need an API key. So the `tiktok` texts are the public captions as a search engine shows them, with their line breaks lost (two spaces often mark one); the `youtube` and `paste` texts are written in the style of real ones. `origin` says which.

Caption gold rules, on top of `../README.md`:
- title: the dish's name where the caption writes one ("Msemen", "One Pot Creamy Sausage & Peppers Pasta"), without "recipe" around it ("CHILI RECIPE" is "CHILI"); else the caption's opening phrase; "" when the caption opens with its ingredients. Ads and promos ("Anzeige", "follow for more") are not the opening. A YouTube video's title is its own.
- Where the line breaks were lost, a line is what the creator evidently wrote as one: a bullet, an amount, two spaces.
- steps: the method as the caption writes it; a paragraph with no numbering is one step. Not tips, storage notes, sign-offs ("¡A DISFRUTAR!") or questions to the viewer.
- is_recipe false: a caption with no ingredient list (a dish name and hashtags, "ingredients in the comments", "recipe follows").
