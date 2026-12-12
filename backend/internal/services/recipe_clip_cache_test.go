package services

import (
	"context"
	"errors"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestRecipeClipCacheAnswersTheSameRecipeWithoutFetchingAgain(t *testing.T) {
	cache := NewRecipeClipCache(time.Hour, 10)
	var fetches atomic.Int32
	fetch := func(_ context.Context, u string) (*RecipeClipResponse, error) {
		fetches.Add(1)
		return &RecipeClipResponse{Title: "Stew", SourceURL: "https://example.com/stew"}, nil
	}
	for _, link := range []string{
		"https://www.example.com/stew/?utm_source=pinterest#recipe",
		"https://example.com/stew",
		"HTTPS://Example.com/stew/",
	} {
		got, err := cache.Clip(context.Background(), link, fetch)
		require.NoError(t, err)
		assert.Equal(t, "Stew", got.Title)
	}
	assert.Equal(t, int32(1), fetches.Load())
}

func TestRecipeClipCacheSharesOneFetchAndKeepsNoFailure(t *testing.T) {
	cache := NewRecipeClipCache(time.Hour, 10)
	var fetches atomic.Int32
	release := make(chan struct{})
	fetch := func(_ context.Context, u string) (*RecipeClipResponse, error) {
		fetches.Add(1)
		<-release
		return nil, errors.New("http 403")
	}
	var wg sync.WaitGroup
	for i := 0; i < 5; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, err := cache.Clip(context.Background(), "https://example.com/a", fetch)
			assert.Error(t, err)
		}()
	}
	time.Sleep(50 * time.Millisecond)
	close(release)
	wg.Wait()
	assert.Equal(t, int32(1), fetches.Load())

	_, err := cache.Clip(context.Background(), "https://example.com/a", fetch)
	assert.Error(t, err)
	assert.Equal(t, int32(2), fetches.Load(), "a failure is fetched again")
}

func TestRecipeClipCacheExpires(t *testing.T) {
	cache := NewRecipeClipCache(time.Hour, 10)
	now := time.Date(2026, 12, 11, 12, 0, 0, 0, time.UTC)
	cache.now = func() time.Time { return now }
	var fetches atomic.Int32
	fetch := func(_ context.Context, u string) (*RecipeClipResponse, error) {
		fetches.Add(1)
		return &RecipeClipResponse{Title: "Stew"}, nil
	}
	_, _ = cache.Clip(context.Background(), "https://example.com/a", fetch)
	now = now.Add(2 * time.Hour)
	_, _ = cache.Clip(context.Background(), "https://example.com/a", fetch)
	assert.Equal(t, int32(2), fetches.Load())
}
