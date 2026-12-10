package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/assert"

	fxsvc "github.com/mitlist-app/mitlist/internal/services/fx"
)

// An expense dated in the past is converted at that day's rate: GET /fx/rate
// takes an optional date, fetches each day's rate once, and reads today's
// rate for no date or a day not yet come.
func TestFxRateOnADay(t *testing.T) {
	var mu sync.Mutex
	fetched := map[string]int{}
	rates := map[string]float64{"latest": 0.92, "2024-01-15": 0.91}
	feed := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		day := strings.TrimPrefix(r.URL.Path, "/v1/")
		mu.Lock()
		fetched[day]++
		mu.Unlock()
		rate, ok := rates[day]
		if !ok {
			http.NotFound(w, r)
			return
		}
		fmt.Fprintf(w, `{"rates":{%q:%g}}`, r.URL.Query().Get("to"), rate)
	}))
	defer feed.Close()

	router := chi.NewRouter()
	NewFxHandler(fxsvc.NewRateService(fxsvc.NewFrankfurterProvider(feed.URL+"/v1", ""), true)).RegisterRoutes(router)
	get := func(query string) (int, fxRateResponse) {
		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, httptest.NewRequest("GET", "/fx/rate?from=USD&to=EUR"+query, nil))
		var body fxRateResponse
		_ = json.Unmarshal(rec.Body.Bytes(), &body)
		return rec.Code, body
	}

	_, onDay := get("&date=2024-01-15")
	assert.Equal(t, 0.91, onDay.Rate, "the rate of the day asked for")
	_, today := get("")
	assert.Equal(t, 0.92, today.Rate, "no date reads today's rate")
	_, future := get("&date=" + time.Now().UTC().AddDate(0, 0, 30).Format("2006-01-02"))
	assert.Equal(t, 0.92, future.Rate, "a day not yet come reads today's rate")
	_, again := get("&date=2024-01-15")
	assert.Equal(t, 0.91, again.Rate)
	assert.Equal(t, 1, fetched["2024-01-15"], "a day's rate is fetched once")

	code, _ := get("&date=15/01/2024")
	assert.Equal(t, http.StatusBadRequest, code, "a date that is not YYYY-MM-DD")
}
