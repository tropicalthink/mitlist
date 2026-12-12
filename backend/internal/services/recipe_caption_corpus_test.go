package services

import (
	"errors"
	"os"
	"path/filepath"
	"sort"
	"testing"
	"time"
)

// The caption corpus: recipes written as free text (TikTok captions,
// YouTube descriptions, pasted recipes) in en, de, fr, es and nl, with
// hand-checked gold (testdata/recipes/captions). The texts are not in the
// repo: they are read from RECIPE_CORPUS_DIR/captions/text (recipeCorpusDir).
// TestRecipeCaptionCorpus reads each with ParseRecipeText, scores it with the
// page corpus's scorer and holds every score at or above captions/floors.json,
// which only goes up.
//
// RECIPE_CORPUS_VERBOSE=1 logs the misses; RECIPE_CAPTION_DUMP=1 logs each
// reading's title and method.

type captionEntry struct {
	ID     string `json:"id"`
	Lang   string `json:"lang"`
	Kind   string `json:"kind"`
	Origin string `json:"origin"`
	URL    string `json:"url"`
	// Title is a YouTube video's own title, which comes apart from its
	// description.
	Title string `json:"title"`
}

func TestRecipeCaptionCorpus(t *testing.T) {
	texts := filepath.Join(recipeCorpusDir(t), "captions", "text")
	dir := filepath.Join("testdata", "recipes", "captions")
	var entries []captionEntry
	readJSONFile(t, filepath.Join(dir, "corpus.json"), &entries)
	floors := map[string]float64{}
	readJSONFile(t, filepath.Join(dir, "floors.json"), &floors)

	all := newCorpusScores()
	byLang := map[string]*corpusScores{}
	var durations []time.Duration
	for _, e := range entries {
		text, err := os.ReadFile(filepath.Join(texts, e.ID+".txt"))
		if err != nil {
			t.Fatalf("%s: %v", e.ID, err)
		}
		var gold goldRecipe
		readJSONFile(t, filepath.Join(dir, "gold", e.ID+".json"), &gold)

		start := time.Now()
		got, perr := ParseRecipeText(string(text))
		durations = append(durations, time.Since(start))
		if !gold.IsRecipe && !errors.Is(perr, ErrNoRecipeInText) {
			t.Errorf("%s: not a recipe, want ErrNoRecipeInText, got %v", e.ID, perr)
		}
		if got != nil && e.Title != "" {
			got.Title = e.Title
		}
		if os.Getenv("RECIPE_CAPTION_DUMP") != "" && got != nil {
			t.Logf("%s: title %q\n  steps: %q", e.ID, got.Title, got.InstructionsMD)
		}

		page := corpusEntry{ID: e.ID, Lang: e.Lang}
		for _, key := range []string{e.Lang, corpusSplit(e.ID)} {
			if byLang[key] == nil {
				byLang[key] = newCorpusScores()
			}
		}
		for _, s := range []*corpusScores{all, byLang[e.Lang], byLang[corpusSplit(e.ID)]} {
			scoreCorpusPage(s, page, gold, got, perr)
		}
	}
	sort.Slice(durations, func(i, j int) bool { return durations[i] < durations[j] })
	t.Log("\n" + corpusScoreboard(all, byLang, len(entries), durations))
	if os.Getenv("RECIPE_CORPUS_VERBOSE") != "" {
		for _, m := range all.misses {
			t.Log(m)
		}
	}
	for k, floor := range floors {
		v, ok := all.metrics[k]
		if !ok {
			t.Errorf("floor %s: metric not measured", k)
			continue
		}
		if v.rate() < floor-1e-9 {
			t.Errorf("%s = %.4f, below its floor %.4f", k, v.rate(), floor)
		}
	}
}
