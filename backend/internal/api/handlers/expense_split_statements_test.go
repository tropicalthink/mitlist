package handlers

import (
	"context"
	"fmt"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/safego"
)

// Adding an expense costs the same number of statements whoever it is split
// between: in a 120-person hall an expense shared by everyone sent 258
// (a membership lookup and an insert per person) where one shared by three
// sent 18.
func TestCreateExpense_StatementsDoNotGrowWithItsPeople(t *testing.T) {
	names := []string{"ana"}
	for i := 1; i < 12; i++ {
		names = append(names, fmt.Sprintf("p%d", i))
	}
	h := newChurnHouse(t, names...)
	tr := &scaleTracer{}
	router, _ := scaleRouter(t, tr)
	h.router = router

	statements := func(between []string) int {
		tr.take()
		h.expense("ana", 120000, between...)
		require.True(t, safego.Wait(context.Background()), "its news is saved after the answer")
		n := 0
		for _, st := range tr.take() {
			// The live stream reads the event back in its own time, sometimes
			// within this count and sometimes after it.
			if !strings.Contains(st.SQL, "FROM sse_events") {
				n++
			}
		}
		return n
	}
	statements(names[:3]) // warm the prepared statements
	three, twelve := statements(names[:3]), statements(names)
	require.Equal(t, three, twelve, "an expense split 12 ways sends more statements than one split 3 ways")
}
