package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// loseAnswer leaves key as a node leaves it that saved the change and died (or
// lost its database connection on the commit) before it kept the answer: the
// phone's next try runs again.
func loseAnswer(t *testing.T, key string) {
	t.Helper()
	tag, err := testDB.Exec(context.Background(), `
		UPDATE request_idempotency SET state = 'processing', created_at = 'epoch', response_status = NULL,
			response_content_type = NULL, response_body = NULL, completed_at = NULL
		WHERE idempotency_key = $1`, key)
	require.NoError(t, err)
	require.EqualValues(t, 1, tag.RowsAffected())
}

// An amount whose answer was lost after it went onto a line already there
// counts once when the phone sends it again, alone or in a batch, and also
// when the line was ticked off or deleted in between.
func TestListAddAmount_LostAnswerCountsOnce(t *testing.T) {
	for _, batch := range []bool{false, true} {
		for _, between := range []string{"", "ticked", "deleted"} {
			name := "alone"
			if batch {
				name = "in a batch"
			}
			t.Run(name+" "+between, func(t *testing.T) {
				f := newListOpsFixture(t, "lost-amount@example.com")
				router := newListOpsRouter(t, newTestGroupRepo(), nil)
				base := "/lists/" + f.listID.String() + "/items"
				add := map[string]any{"name": "Milk", "amount": 2, "unit": "l"}
				send := func(key string, body map[string]any) (int, json.RawMessage) {
					if batch {
						r := sendListOps(t, router, f.token, []map[string]any{
							{"method": "POST", "path": base + "/add", "idempotency_key": key, "body": body},
						}, nil)
						require.Len(t, r, 1)
						return r[0].Status, r[0].Body
					}
					req := buildRequest(t, http.MethodPost, "/api/v1"+base+"/add", body, f.token)
					req.Header.Set("Idempotency-Key", key)
					res := httptest.NewRecorder()
					router.ServeHTTP(res, req)
					return res.Code, res.Body.Bytes()
				}
				status, body := send("first", map[string]any{"name": "Milk", "amount": 1, "unit": "l"})
				require.Less(t, status, 300, "%s", body)
				var line struct {
					ID       uuid.UUID `json:"id"`
					Quantity float64   `json:"quantity"`
				}
				require.NoError(t, json.Unmarshal(body, &line))
				made := line.ID

				status, body = send("second", add)
				require.Less(t, status, 300, "%s", body)
				loseAnswer(t, "second")
				switch between {
				case "ticked":
					_, err := testDB.Exec(context.Background(), "UPDATE list_items SET checked = true WHERE id = $1", made)
					require.NoError(t, err)
				case "deleted":
					_, err := testDB.Exec(context.Background(), "UPDATE list_items SET deleted_at = now() WHERE id = $1", made)
					require.NoError(t, err)
				}

				status, body = send("second", add)
				require.Less(t, status, 300, "%s", body)
				require.NoError(t, json.Unmarshal(body, &line))
				assert.Equal(t, made, line.ID)
				assert.InDelta(t, 3, line.Quantity, 0.001)
				var lines int
				var total float64
				require.NoError(t, testDB.QueryRow(context.Background(),
					"SELECT count(*), sum(quantity) FROM list_items WHERE list_id = $1", f.listID).Scan(&lines, &total))
				assert.Equal(t, 1, lines)
				assert.InDelta(t, 3, total, 0.001)

				// Another add of the same words is another amount.
				if between == "" {
					status, body = send("third", add)
					require.Less(t, status, 300, "%s", body)
					require.NoError(t, json.Unmarshal(body, &line))
					assert.InDelta(t, 5, line.Quantity, 0.001)
				}
			})
		}
	}
}

// A new line whose answer was lost and which a housemate deleted before the
// phone asked again stays deleted, and the phone gets an answer.
func TestListAdd_LostAnswerOfALineDeletedSince(t *testing.T) {
	for _, path := range []string{"", "/add"} {
		t.Run("items"+path, func(t *testing.T) {
			f := newListOpsFixture(t, "lost-line@example.com")
			router := newListOpsRouter(t, newTestGroupRepo(), nil)
			send := func() int {
				body := map[string]any{"name": "Milk", "amount": 1}
				if path == "" {
					body = map[string]any{"name": "Milk", "quantity": 1}
				}
				req := buildRequest(t, http.MethodPost, "/api/v1/lists/"+f.listID.String()+"/items"+path, body, f.token)
				req.Header.Set("Idempotency-Key", "only")
				res := httptest.NewRecorder()
				router.ServeHTTP(res, req)
				return res.Code
			}
			require.Less(t, send(), 300)
			loseAnswer(t, "only")
			_, err := testDB.Exec(context.Background(), "UPDATE list_items SET deleted_at = now() WHERE list_id = $1", f.listID)
			require.NoError(t, err)
			assert.Less(t, send(), 300)
			var open, all int
			require.NoError(t, testDB.QueryRow(context.Background(),
				"SELECT count(*) FILTER (WHERE deleted_at IS NULL), count(*) FROM list_items WHERE list_id = $1", f.listID).Scan(&open, &all))
			assert.Equal(t, 0, open)
			assert.Equal(t, 1, all)
		})
	}
}
