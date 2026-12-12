package services

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"os"
	"regexp"
	"strings"
	"time"

	"github.com/mitlist-app/mitlist/internal/security"
)

// ------------------------------------------------------------------
// Recipes shared as videos
//
// A TikTok or YouTube link is read only through the host's public,
// documented endpoint: TikTok's oEmbed, YouTube's Data API v3 when the
// server has YOUTUBE_API_KEY, else YouTube's oEmbed. No page of either
// site is fetched, nothing behind a login, under our own user agent. The
// caption or description is read by ParseRecipeText; one that links to a
// recipe page on a site imports that page instead.
//
// Instagram and Facebook are not here: their oEmbed needs an app token.
// ------------------------------------------------------------------

// VideoWithoutRecipeError answers a video whose post carries no recipe
// text. Clip holds what is known of the video (title, picture, link), so
// the app can still save the link.
type VideoWithoutRecipeError struct{ Clip RecipeClipResponse }

func (e *VideoWithoutRecipeError) Error() string { return "this video has no recipe text" }

// videoPost is what a host tells about one post.
type videoPost struct {
	Link     string // the post's canonical link
	Title    string // the video's own title; "" where the caption is all there is (TikTok)
	Text     string // caption or description; "" when the host gives none
	ImageURL string
	Author   string
}

// videoHost is one video site: which links are its posts, and how to read one.
type videoHost struct {
	name  string
	hosts []string // every hostname of the site
	// post is the canonical link of the post u points at, "" when u is not one.
	post func(u *url.URL) string
	// short says u is a short link that redirects to a post.
	short func(u *url.URL) bool
	read  func(ctx context.Context, v *videoReader, link string) (videoPost, error)
}

var videoHosts = []videoHost{tiktokHost, youtubeHost}

// videoReader holds the ways out to the network, so tests can answer them
// from saved fixtures.
type videoReader struct {
	getJSON func(ctx context.Context, endpoint string, out any) error
	// redirect answers where one redirect of link leads.
	redirect   func(ctx context.Context, link string) (string, error)
	importPage func(ctx context.Context, link string) (*RecipeClipResponse, error)
	youtubeKey string
}

// importVideoPost answers a TikTok or YouTube link; ok is false for any
// other link, which the page import handles.
func (s *RecipeScrapingService) importVideoPost(ctx context.Context, rawURL string) (*RecipeClipResponse, bool, error) {
	v := &videoReader{
		getJSON:    fetchPublicJSON,
		redirect:   followOneRedirect,
		importPage: s.ScrapeRecipe,
		youtubeKey: strings.TrimSpace(os.Getenv("YOUTUBE_API_KEY")),
	}
	return v.importVideo(ctx, rawURL)
}

func (v *videoReader) importVideo(ctx context.Context, rawURL string) (*RecipeClipResponse, bool, error) {
	u, err := url.Parse(strings.TrimSpace(rawURL))
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") {
		return nil, false, nil
	}
	for i := range videoHosts {
		h := &videoHosts[i]
		if !containsString(h.hosts, strings.ToLower(u.Hostname())) {
			continue
		}
		link := h.post(u)
		if link == "" && h.short != nil && h.short(u) {
			target, err := v.redirect(ctx, u.String())
			if err != nil {
				return nil, true, fmt.Errorf("could not open this %s link", h.name)
			}
			tu, err := url.Parse(target)
			if err != nil || h.post(tu) == "" {
				return nil, true, fmt.Errorf("this %s link does not lead to a video", h.name)
			}
			link = h.post(tu)
		}
		if link == "" {
			// A profile, a search, a playlist: never fetched as a page.
			return nil, true, fmt.Errorf("this %s link is not a video", h.name)
		}
		post, err := h.read(ctx, v, link)
		if err != nil {
			return nil, true, err
		}
		clip, err := v.recipeOf(ctx, post)
		return clip, true, err
	}
	return nil, false, nil
}

// recipeOf turns a post into a recipe: the recipe page its text links to,
// else the recipe written in the text.
func (v *videoReader) recipeOf(ctx context.Context, post videoPost) (*RecipeClipResponse, error) {
	if page := recipePageLink(post.Text); page != "" && v.importPage != nil {
		if clip, err := v.importPage(ctx, page); err == nil && clip != nil && len(clip.Ingredients) > 0 {
			clip.VideoURL = post.Link
			if clip.ImageURL == nil && post.ImageURL != "" {
				img := post.ImageURL
				clip.ImageURL = &img
			}
			return clip, nil
		}
	}
	clip, err := ParseRecipeText(post.Text)
	if err != nil {
		bare := RecipeClipResponse{Title: post.Title, SourceURL: post.Link, VideoURL: post.Link, Author: post.Author}
		if bare.Title == "" {
			bare.Title = captionOpening(post.Text)
		}
		if post.ImageURL != "" {
			img := post.ImageURL
			bare.ImageURL = &img
			bare.ImageOptions = []string{img}
		}
		return nil, &VideoWithoutRecipeError{Clip: bare}
	}
	if post.Title != "" {
		clip.Title = post.Title
	}
	if clip.Title == "" {
		clip.Title = "Untitled Recipe"
	}
	clip.SourceURL = post.Link
	clip.VideoURL = post.Link
	clip.Author = post.Author
	if post.ImageURL != "" {
		img := post.ImageURL
		clip.ImageURL = &img
		clip.ImageOptions = []string{img}
	}
	return clip, nil
}

// ---- TikTok ----

var tiktokPostRe = regexp.MustCompile(`^/@([\w.-]+)/(video|photo)/(\d+)`)

var tiktokHost = videoHost{
	name:  "TikTok",
	hosts: []string{"tiktok.com", "www.tiktok.com", "m.tiktok.com", "vm.tiktok.com", "vt.tiktok.com"},
	post: func(u *url.URL) string {
		m := tiktokPostRe.FindStringSubmatch(u.Path)
		if m == nil {
			return ""
		}
		return "https://www.tiktok.com/@" + m[1] + "/" + m[2] + "/" + m[3]
	},
	short: func(u *url.URL) bool {
		switch h := strings.ToLower(u.Hostname()); h {
		case "vm.tiktok.com", "vt.tiktok.com":
			return len(u.Path) > 1
		case "tiktok.com", "www.tiktok.com":
			return strings.HasPrefix(u.Path, "/t/")
		}
		return false
	},
	read: func(ctx context.Context, v *videoReader, link string) (videoPost, error) {
		// https://developers.tiktok.com/doc/embed-videos: the caption was
		// "title". As of 2026-12 the answer has no title, author or
		// thumbnail, so the post reads as a video without recipe text.
		var o oEmbedAnswer
		if err := v.getJSON(ctx, "https://www.tiktok.com/oembed?url="+url.QueryEscape(link), &o); err != nil {
			return videoPost{}, fmt.Errorf("could not read this TikTok video: %w", err)
		}
		return videoPost{Link: link, Text: o.Title, ImageURL: o.ThumbnailURL, Author: o.AuthorName}, nil
	},
}

// oEmbedAnswer is the part of an oEmbed answer (oembed.com) read here.
type oEmbedAnswer struct {
	Title        string `json:"title"`
	AuthorName   string `json:"author_name"`
	ThumbnailURL string `json:"thumbnail_url"`
}

// ---- YouTube ----

var youtubeIDRe = regexp.MustCompile(`^[A-Za-z0-9_-]{11}$`)

var youtubeHost = videoHost{
	name:  "YouTube",
	hosts: []string{"youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be"},
	post: func(u *url.URL) string {
		id := ""
		switch strings.ToLower(u.Hostname()) {
		case "youtu.be":
			id = strings.Trim(u.Path, "/")
		case "youtube.com", "www.youtube.com", "m.youtube.com":
			switch parts := strings.Split(strings.Trim(u.Path, "/"), "/"); {
			case parts[0] == "watch":
				id = u.Query().Get("v")
			case len(parts) == 2 && (parts[0] == "shorts" || parts[0] == "live"):
				id = parts[1]
			}
		}
		if !youtubeIDRe.MatchString(id) {
			return ""
		}
		return "https://www.youtube.com/watch?v=" + id
	},
	read: func(ctx context.Context, v *videoReader, link string) (videoPost, error) {
		if v.youtubeKey != "" {
			if post, err := v.readYouTubeAPI(ctx, link); err == nil {
				return post, nil
			}
			// Quota spent or key refused: the public oEmbed still names the video.
		}
		var o oEmbedAnswer
		if err := v.getJSON(ctx, "https://www.youtube.com/oembed?format=json&url="+url.QueryEscape(link), &o); err != nil {
			return videoPost{}, fmt.Errorf("could not read this YouTube video: %w", err)
		}
		return videoPost{Link: link, Title: o.Title, ImageURL: o.ThumbnailURL, Author: o.AuthorName}, nil
	},
}

// youtubeVideos is the part of a videos.list answer read here
// (https://developers.google.com/youtube/v3/docs/videos/list).
type youtubeVideos struct {
	Items []struct {
		Snippet struct {
			Title        string `json:"title"`
			Description  string `json:"description"`
			ChannelTitle string `json:"channelTitle"`
			Thumbnails   map[string]struct {
				URL string `json:"url"`
			} `json:"thumbnails"`
		} `json:"snippet"`
	} `json:"items"`
}

func (v *videoReader) readYouTubeAPI(ctx context.Context, link string) (videoPost, error) {
	id := strings.TrimPrefix(link, "https://www.youtube.com/watch?v=")
	q := url.Values{"part": {"snippet"}, "id": {id}, "key": {v.youtubeKey}}
	var ans youtubeVideos
	if err := v.getJSON(ctx, "https://www.googleapis.com/youtube/v3/videos?"+q.Encode(), &ans); err != nil {
		return videoPost{}, err
	}
	if len(ans.Items) == 0 {
		return videoPost{}, fmt.Errorf("youtube has no such video")
	}
	sn := ans.Items[0].Snippet
	post := videoPost{Link: link, Title: sn.Title, Text: sn.Description, Author: sn.ChannelTitle}
	for _, size := range []string{"maxres", "standard", "high", "medium", "default"} {
		if t, ok := sn.Thumbnails[size]; ok && t.URL != "" {
			post.ImageURL = t.URL
			break
		}
	}
	return post, nil
}

// ---- a recipe page linked from the post ----

// notRecipeHosts are link shorteners, shops and social sites: a link to
// one is never the recipe page.
var notRecipeHosts = []string{
	"bit.ly", "tinyurl.com", "t.co", "goo.gl", "ow.ly", "buff.ly", "geni.us", "amzn.to", "amzn.eu", "a.co",
	"rebrand.ly", "cutt.ly", "rb.gy", "shorturl.at", "tidd.ly", "howl.me", "go.magik.ly", "bit.do", "lnk.to",
	"linktr.ee", "beacons.ai", "lnk.bio", "linkin.bio", "solo.to", "stan.store", "liketoknow.it", "shopltk.com", "shopmy.us",
	"amazon.com", "amazon.de", "amazon.fr", "amazon.es", "amazon.nl", "amazon.co.uk", "amazon.ca", "etsy.com", "ebay.com",
	"instagram.com", "facebook.com", "fb.com", "tiktok.com", "youtube.com", "youtu.be", "twitter.com", "x.com",
	"threads.net", "pinterest.com", "pin.it", "snapchat.com", "twitch.tv", "discord.gg", "discord.com",
	"patreon.com", "ko-fi.com", "buymeacoffee.com", "spotify.com", "apple.com", "substack.com",
}

func isNotRecipeHost(host string) bool {
	host = strings.TrimPrefix(strings.ToLower(host), "www.")
	if strings.HasPrefix(host, "shop.") || strings.HasPrefix(host, "store.") {
		return true
	}
	for _, h := range notRecipeHosts {
		if host == h || strings.HasSuffix(host, "."+h) {
			return true
		}
	}
	return false
}

var recipeWordRe = regexp.MustCompile(`(?i)recipe|rezept|recette|receta|recept|ricetta`)

// recipePageLink is the link in a post's text that leads to its recipe
// written on a site: a link whose line or address says "recipe" in one of
// the five languages ("Full recipe: https://…", "…/rezepte/…").
func recipePageLink(text string) string {
	for _, line := range strings.Split(text, "\n") {
		for _, raw := range urlRe.FindAllString(line, -1) {
			raw = strings.TrimRight(raw, ").,;!?»\"'")
			u, err := url.Parse(raw)
			if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Hostname() == "" || isNotRecipeHost(u.Hostname()) {
				continue
			}
			before := line[:strings.Index(line, raw)]
			if recipeWordRe.MatchString(before) || recipeWordRe.MatchString(u.Host+u.Path) {
				return u.String()
			}
		}
	}
	return ""
}

// ---- the network ----

// videoImportUserAgent names us: the endpoints read here are APIs, asked
// as ourselves.
const videoImportUserAgent = "mitlist-recipe-import/1.0"

// fetchPublicJSON reads a public JSON endpoint through the SSRF guard. Its
// errors name the host only: the endpoint may carry an API key.
func fetchPublicJSON(ctx context.Context, endpoint string, out any) error {
	validated, err := security.ValidateAndResolveURL(ctx, endpoint)
	if err != nil {
		return fmt.Errorf("endpoint not allowed")
	}
	host := validated.URL.Hostname()
	resp, err := doOnce(ctx, validated, "application/json")
	if err != nil {
		return fmt.Errorf("%s did not answer", host)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("%s answered %d", host, resp.StatusCode)
	}
	body, err := readUpTo(resp.Body, 1<<20)
	if err != nil {
		return fmt.Errorf("%s answered too much", host)
	}
	if err := json.Unmarshal(body, out); err != nil {
		return fmt.Errorf("%s answered something unreadable", host)
	}
	return nil
}

// followOneRedirect answers where a short link leads, without following it.
func followOneRedirect(ctx context.Context, link string) (string, error) {
	validated, err := security.ValidateAndResolveURL(ctx, link)
	if err != nil {
		return "", fmt.Errorf("link not allowed")
	}
	resp, err := doOnce(ctx, validated, "text/html")
	if err != nil {
		return "", fmt.Errorf("%s did not answer", validated.URL.Hostname())
	}
	defer resp.Body.Close()
	if resp.StatusCode < 300 || resp.StatusCode >= 400 {
		return "", fmt.Errorf("%s did not redirect", validated.URL.Hostname())
	}
	loc, err := resp.Location()
	if err != nil {
		return "", fmt.Errorf("invalid redirect")
	}
	return loc.String(), nil
}

// doOnce sends one GET to a validated address and follows no redirect.
func doOnce(ctx context.Context, validated *security.ValidatedURL, accept string) (*http.Response, error) {
	client := &http.Client{
		Timeout:       10 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
	if t := security.NewPinnedTransport(validated); t != nil {
		client.Transport = t
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, validated.URL.String(), nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", videoImportUserAgent)
	req.Header.Set("Accept", accept)
	return client.Do(req)
}
