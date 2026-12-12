# Video post samples (plan 062)

Answers in the shapes TikTok and YouTube use for a post, written by us for `recipe_video_sources_test.go`. The post ids, creators and captions are made up. The answers captured from the real services are kept with the corpus outside the repo (`posts/`, see `../README.md`).

- `tiktok_oembed.json`: TikTok's oEmbed as it answers today: no `title` (the caption), `author_name` or `thumbnail_url`.
- `tiktok_oembed_caption.json`: the oEmbed shape TikTok documents, with the caption in `title`.
- `youtube_oembed.json`: YouTube's oEmbed for a video.
- `youtube_videos_list.json`: the Data API v3 `videos.list` answer (`part=snippet`) with a recipe in the description.
