package services

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// fakeVideoNet answers the video importer's requests from fixtures (our own
// samples in testdata/recipes/video_samples, or the saved answers of the real
// services in the corpus folder) and records what it was asked.
type fakeVideoNet struct {
	t *testing.T
	// dir holds the fixtures; testdata/recipes/video_samples when empty.
	dir string
	// answers maps an endpoint prefix to the fixture that answers it; any
	// other endpoint fails as a host would.
	answers   map[string]string
	redirects map[string]string
	page      func(link string) (*RecipeClipResponse, error)

	asked []string
	pages []string
}

func (f *fakeVideoNet) reader(youtubeKey string) *videoReader {
	return &videoReader{
		getJSON: func(_ context.Context, endpoint string, out any) error {
			f.asked = append(f.asked, endpoint)
			for prefix, name := range f.answers {
				if strings.HasPrefix(endpoint, prefix) {
					dir := f.dir
					if dir == "" {
						dir = filepath.Join("testdata", "recipes", "video_samples")
					}
					b, err := os.ReadFile(filepath.Join(dir, name))
					if err != nil {
						f.t.Fatal(err)
					}
					return json.Unmarshal(b, out)
				}
			}
			return fmt.Errorf("host answered 403")
		},
		redirect: func(_ context.Context, link string) (string, error) {
			f.asked = append(f.asked, link)
			if to, ok := f.redirects[link]; ok {
				return to, nil
			}
			return "", fmt.Errorf("did not redirect")
		},
		importPage: func(_ context.Context, link string) (*RecipeClipResponse, error) {
			f.pages = append(f.pages, link)
			if f.page == nil {
				return nil, fmt.Errorf("could not extract recipe data from this url")
			}
			return f.page(link)
		},
		youtubeKey: youtubeKey,
	}
}

const (
	tiktokOEmbed  = "https://www.tiktok.com/oembed?url="
	youtubeOEmbed = "https://www.youtube.com/oembed?format=json&url="
	youtubeAPI    = "https://www.googleapis.com/youtube/v3/videos?"
	ttPost        = "https://www.tiktok.com/@examplecook/video/7400000000000000001"
	ytPost        = "https://www.youtube.com/watch?v=aBcDeFgHiJk"
)

func TestVideoLinksAreReadAsTheirPost(t *testing.T) {
	cases := []struct{ link, asked string }{
		{ttPost + "?is_from_webapp=1&sender_device=pc", tiktokOEmbed + url.QueryEscape(ttPost)},
		{"https://m.tiktok.com/@examplecook/video/7400000000000000001", tiktokOEmbed + url.QueryEscape(ttPost)},
		{"https://www.youtube.com/watch?v=aBcDeFgHiJk&t=30s", youtubeOEmbed + url.QueryEscape(ytPost)},
		{"https://youtu.be/aBcDeFgHiJk?si=abc", youtubeOEmbed + url.QueryEscape(ytPost)},
		{"https://www.youtube.com/shorts/aBcDeFgHiJk", youtubeOEmbed + url.QueryEscape(ytPost)},
		{"https://m.youtube.com/watch?v=aBcDeFgHiJk", youtubeOEmbed + url.QueryEscape(ytPost)},
	}
	for _, c := range cases {
		net := &fakeVideoNet{t: t}
		_, ok, _ := net.reader("").importVideo(context.Background(), c.link)
		if !ok {
			t.Errorf("%s: not read as a video", c.link)
			continue
		}
		if len(net.asked) != 1 || net.asked[0] != c.asked {
			t.Errorf("%s: asked %v, want [%s]", c.link, net.asked, c.asked)
		}
	}
}

func TestOtherLinksAreLeftToThePageImport(t *testing.T) {
	net := &fakeVideoNet{t: t}
	for _, link := range []string{"https://www.chefkoch.de/rezepte/1/pasta.html", "https://example.com/watch?v=aBcDeFgHiJk", "not a link"} {
		if _, ok, _ := net.reader("").importVideo(context.Background(), link); ok {
			t.Errorf("%s: read as a video", link)
		}
	}
	if len(net.asked) != 0 {
		t.Errorf("asked %v", net.asked)
	}
}

func TestAVideoSiteLinkThatIsNoVideoIsNeverFetched(t *testing.T) {
	net := &fakeVideoNet{t: t}
	for _, link := range []string{"https://www.tiktok.com/@examplecook", "https://www.youtube.com/playlist?list=PL123", "https://www.youtube.com/@cook"} {
		clip, ok, err := net.reader("").importVideo(context.Background(), link)
		if !ok || err == nil || clip != nil {
			t.Errorf("%s: ok=%v err=%v clip=%v, want refused", link, ok, err, clip)
		}
	}
	if len(net.asked) != 0 {
		t.Errorf("asked %v", net.asked)
	}
}

func TestTikTokPostWithoutCaptionIsAVideoWithoutRecipe(t *testing.T) {
	net := &fakeVideoNet{t: t, answers: map[string]string{tiktokOEmbed: "tiktok_oembed.json"}}
	clip, _, err := net.reader("").importVideo(context.Background(), ttPost)
	var noRecipe *VideoWithoutRecipeError
	if clip != nil || !errors.As(err, &noRecipe) {
		t.Fatalf("got %v, %v; want VideoWithoutRecipeError", clip, err)
	}
	if noRecipe.Clip.SourceURL != ttPost || noRecipe.Clip.VideoURL != ttPost {
		t.Errorf("clip links %q %q, want the post", noRecipe.Clip.SourceURL, noRecipe.Clip.VideoURL)
	}
}

func TestTikTokCaptionIsReadAsTheRecipe(t *testing.T) {
	net := &fakeVideoNet{t: t, answers: map[string]string{tiktokOEmbed: "tiktok_oembed_caption.json"}}
	clip, _, err := net.reader("").importVideo(context.Background(), ttPost)
	if err != nil {
		t.Fatal(err)
	}
	if len(clip.Ingredients) < 8 || clip.Ingredients[0].Name != "olive oil" || clip.Ingredients[0].UnitCode != "tbsp" {
		t.Errorf("ingredients %+v", clip.Ingredients)
	}
	if !strings.HasPrefix(clip.InstructionsMD, "Heat a wide pan") {
		t.Errorf("method %q", clip.InstructionsMD)
	}
	if clip.SourceURL != ttPost || clip.VideoURL != ttPost || clip.Author != "examplecook" {
		t.Errorf("source %q video %q author %q", clip.SourceURL, clip.VideoURL, clip.Author)
	}
	if clip.ImageURL == nil || *clip.ImageURL != "https://p16-sign.tiktokcdn-us.com/obj/example-cover.jpeg" {
		t.Errorf("image %v", clip.ImageURL)
	}
	// The caption links its creator's site, not a recipe page: no hop.
	if len(net.pages) != 0 {
		t.Errorf("fetched pages %v", net.pages)
	}
}

func TestShortTikTokLinkFollowsOneRedirect(t *testing.T) {
	short := "https://vm.tiktok.com/ZMabc123/"
	net := &fakeVideoNet{t: t,
		answers:   map[string]string{tiktokOEmbed: "tiktok_oembed_caption.json"},
		redirects: map[string]string{short: ttPost + "?_r=1&_t=abc"},
	}
	clip, ok, err := net.reader("").importVideo(context.Background(), short)
	if !ok || err != nil || clip.SourceURL != ttPost {
		t.Fatalf("ok=%v err=%v clip=%v", ok, err, clip)
	}
	if want := []string{short, tiktokOEmbed + url.QueryEscape(ttPost)}; strings.Join(net.asked, " ") != strings.Join(want, " ") {
		t.Errorf("asked %v, want %v", net.asked, want)
	}

	elsewhere := &fakeVideoNet{t: t, redirects: map[string]string{short: "https://www.tiktok.com/login"}}
	if _, ok, err := elsewhere.reader("").importVideo(context.Background(), short); !ok || err == nil {
		t.Errorf("a short link to no video: ok=%v err=%v", ok, err)
	}
}

func TestYouTubeWithoutKeyAsksOnlyTheOEmbed(t *testing.T) {
	net := &fakeVideoNet{t: t, answers: map[string]string{youtubeOEmbed: "youtube_oembed.json"}}
	_, ok, err := net.reader("").importVideo(context.Background(), ytPost)
	var noRecipe *VideoWithoutRecipeError
	if !ok || !errors.As(err, &noRecipe) {
		t.Fatalf("ok=%v err=%v, want VideoWithoutRecipeError", ok, err)
	}
	if noRecipe.Clip.Title != "quick tomato pasta 🍝 weeknight" || noRecipe.Clip.Author != "Example Kitchen " {
		t.Errorf("title %q author %q", noRecipe.Clip.Title, noRecipe.Clip.Author)
	}
	if noRecipe.Clip.ImageURL == nil || *noRecipe.Clip.ImageURL != "https://i.ytimg.com/vi/aBcDeFgHiJk/hqdefault.jpg" {
		t.Errorf("image %v", noRecipe.Clip.ImageURL)
	}
	for _, a := range net.asked {
		if strings.HasPrefix(a, youtubeAPI) {
			t.Errorf("asked the Data API without a key: %s", a)
		}
	}
}

func TestYouTubeDescriptionIsReadWithAKey(t *testing.T) {
	net := &fakeVideoNet{t: t, answers: map[string]string{youtubeAPI: "youtube_videos_list.json"}}
	clip, _, err := net.reader("secret-key").importVideo(context.Background(), ytPost)
	if err != nil {
		t.Fatal(err)
	}
	if clip.Title != "Creamy Mushroom Risotto" || len(clip.Ingredients) != 8 || clip.Servings == nil {
		t.Errorf("title %q, %d ingredients, servings %v", clip.Title, len(clip.Ingredients), clip.Servings)
	}
	if clip.ImageURL == nil || *clip.ImageURL != "https://i.ytimg.com/vi/aBcDeFgHiJk/maxresdefault.jpg" {
		t.Errorf("image %v", clip.ImageURL)
	}
	if len(net.asked) != 1 || !strings.Contains(net.asked[0], "key=secret-key") || !strings.Contains(net.asked[0], "id=aBcDeFgHiJk") {
		t.Errorf("asked %v", net.asked)
	}
	// The description links its written recipe (tried once, it failed
	// here) and a knife on Amazon (never fetched).
	if want := "https://www.example-kitchen.com/mushroom-risotto"; len(net.pages) != 1 || net.pages[0] != want {
		t.Errorf("pages %v, want [%s]", net.pages, want)
	}
}

func TestYouTubeDescriptionLinkingARecipePageImportsThatPage(t *testing.T) {
	page := &RecipeClipResponse{Title: "Creamy Mushroom Risotto", SourceURL: "https://www.example-kitchen.com/mushroom-risotto",
		Ingredients: []RecipeClipIngredient{{Name: "risotto rice"}, {Name: "butter"}}}
	net := &fakeVideoNet{t: t, answers: map[string]string{youtubeAPI: "youtube_videos_list.json"},
		page: func(string) (*RecipeClipResponse, error) { return page, nil }}
	clip, _, err := net.reader("secret-key").importVideo(context.Background(), ytPost)
	if err != nil {
		t.Fatal(err)
	}
	if clip.SourceURL != page.SourceURL || len(clip.Ingredients) != 2 || clip.VideoURL != ytPost {
		t.Errorf("source %q, %d ingredients, video %q", clip.SourceURL, len(clip.Ingredients), clip.VideoURL)
	}
	if clip.ImageURL == nil {
		t.Errorf("the page has no picture: the video's should stand in")
	}
}

func TestYouTubeFallsBackToOEmbedWhenTheAPIRefuses(t *testing.T) {
	net := &fakeVideoNet{t: t, answers: map[string]string{youtubeOEmbed: "youtube_oembed.json"}}
	_, _, err := net.reader("spent-key").importVideo(context.Background(), ytPost)
	var noRecipe *VideoWithoutRecipeError
	if !errors.As(err, &noRecipe) || noRecipe.Clip.Title == "" {
		t.Fatalf("err %v, want a video without recipe named by the oEmbed", err)
	}
	if len(net.asked) != 2 || !strings.HasPrefix(net.asked[0], youtubeAPI) || !strings.HasPrefix(net.asked[1], youtubeOEmbed) {
		t.Errorf("asked %v", net.asked)
	}
}

func TestRecipePageLink(t *testing.T) {
	cases := []struct{ text, want string }{
		{"Full recipe: https://www.example-kitchen.com/garlic-chicken\nMy pan: https://amzn.to/abc", "https://www.example-kitchen.com/garlic-chicken"},
		{"Shop my kitchen: https://amzn.to/abc\nRezept: https://www.chefkoch.de/rezepte/1/x.html.", "https://www.chefkoch.de/rezepte/1/x.html"},
		{"https://www.lecker.de/rezepte/pasta-123", "https://www.lecker.de/rezepte/pasta-123"},
		{"Recipe: https://bit.ly/3abc", ""},
		{"Recipe on my Instagram: https://instagram.com/p/abc", ""},
		{"More recipes on examplecook.com", ""},
		{"My knives: https://www.example-knives.com/chef", ""},
	}
	for _, c := range cases {
		if got := recipePageLink(c.text); got != c.want {
			t.Errorf("%q: %q, want %q", c.text, got, c.want)
		}
	}
}

// The answers the real services gave on 2026-12-11, kept with the corpus
// outside the repo (RECIPE_CORPUS_DIR/posts): TikTok's oEmbed carries no
// caption, so the post is a video without a recipe; YouTube's oEmbed names
// the video and its picture.
func TestVideoSourcesOnSavedAnswers(t *testing.T) {
	dir := recipeCorpusDir(t)
	const (
		savedTikTok  = "https://www.tiktok.com/@flavorsbyfrangipane/video/7460496337373596970"
		savedYouTube = "https://www.youtube.com/watch?v=fygiJlv0SgA"
	)
	posts := filepath.Join(dir, "posts")
	tt := &fakeVideoNet{t: t, dir: posts, answers: map[string]string{tiktokOEmbed: "tiktok_oembed.json"}}
	_, _, err := tt.reader("").importVideo(context.Background(), savedTikTok)
	var noRecipe *VideoWithoutRecipeError
	if !errors.As(err, &noRecipe) {
		t.Errorf("tiktok: %v, want VideoWithoutRecipeError", err)
	}
	yt := &fakeVideoNet{t: t, dir: posts, answers: map[string]string{youtubeOEmbed: "youtube_oembed.json"}}
	_, _, err = yt.reader("").importVideo(context.Background(), savedYouTube)
	if !errors.As(err, &noRecipe) || noRecipe.Clip.Title == "" || noRecipe.Clip.ImageURL == nil {
		t.Errorf("youtube: %v, want a video without recipe with its title and picture", err)
	}
}

func TestVideoPageGivesItsRecipe(t *testing.T) {
	const caption = "Creamy pasta 🍝\nIngredients:\n200 g pasta\n100 ml cream\n2 tbsp pesto\n\nMethod:\nBoil the pasta.\nStir in the cream and pesto."
	data, _ := json.Marshal(caption)
	tiktok := `<html><script id="__UNIVERSAL_DATA_FOR_REHYDRATION__" type="application/json">{"__DEFAULT_SCOPE__":{"webapp.video-detail":{"itemInfo":{"itemStruct":{"desc":` + string(data) + `,"author":{"nickname":"Example Cook"},"video":{"cover":"https://cdn.example.com/c.jpg"}}}}}}</script></html>`
	youtube := `<html><script>var ytInitialPlayerResponse = {"videoDetails":{"title":"Easy pasta","shortDescription":` + string(data) + `,"author":"Example Cook","thumbnail":{"thumbnails":[{"url":"https://i.example.com/s.jpg","width":120},{"url":"https://i.example.com/l.jpg","width":1280}]}}};var x = 1;</script></html>`
	for _, c := range []struct{ link, page, title, image string }{
		{ttPost, tiktok, "", "https://cdn.example.com/c.jpg"},
		{ytPost, youtube, "Easy pasta", "https://i.example.com/l.jpg"},
	} {
		net := &fakeVideoNet{t: t}
		v := net.reader("")
		read := 0
		v.getPage = func(_ context.Context, link string) (string, error) {
			read++
			if link != c.link {
				t.Errorf("read %s, want %s", link, c.link)
			}
			return c.page, nil
		}
		clip, ok, err := v.importVideo(context.Background(), c.link)
		if !ok || err != nil {
			t.Fatalf("%s: ok=%v err=%v", c.link, ok, err)
		}
		if len(clip.Ingredients) != 3 || !strings.Contains(clip.InstructionsMD, "Boil the pasta") {
			t.Errorf("%s: %+v / %q", c.link, clip.Ingredients, clip.InstructionsMD)
		}
		if c.title != "" && clip.Title != c.title || clip.Author != "Example Cook" || clip.ImageURL == nil || *clip.ImageURL != c.image {
			t.Errorf("%s: title %q author %q image %v", c.link, clip.Title, clip.Author, clip.ImageURL)
		}
		if read != 1 || len(net.asked) != 0 {
			t.Errorf("%s: read %d pages and asked %v, want the page once and nothing else", c.link, read, net.asked)
		}
	}
}

// YouTube answers a server it takes for a bot with a page that asks to sign
// in and names no video: that is a no, so only the public oEmbed is left.
func TestYouTubePageThatAsksToSignInIsNotRead(t *testing.T) {
	net := &fakeVideoNet{t: t, answers: map[string]string{youtubeOEmbed: "youtube_oembed.json"}}
	v := net.reader("")
	v.getPage = func(context.Context, string) (string, error) {
		return `<script>var ytInitialPlayerResponse = {"playabilityStatus":{"status":"LOGIN_REQUIRED"}};</script><script>{"attributedDescriptionBodyText":{"content":"200 g pasta\n100 ml cream\n2 tbsp pesto"}}</script>`, nil
	}
	clip, _, err := v.importVideo(context.Background(), ytPost)
	var noRecipe *VideoWithoutRecipeError
	if clip != nil || !errors.As(err, &noRecipe) || noRecipe.Clip.Title == "" {
		t.Fatalf("got %v, %v; want the video's title and no recipe", clip, err)
	}
}
