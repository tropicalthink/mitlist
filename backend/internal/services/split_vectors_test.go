package services

import (
	"encoding/json"
	"os"
	"testing"

	"github.com/google/uuid"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// The app computes the splits of an expense it has not synced yet with its
// own copy of the split rule (FinanceRepository.localExpenseSplits). Both
// copies check the same vectors, so the splits a person sees offline are the
// ones the server records.
func TestBuildSplitsMatchesSharedVectors(t *testing.T) {
	raw, err := os.ReadFile("../../../contracts/splits/split_vectors_v1.json")
	require.NoError(t, err)
	var doc struct {
		Cases []struct {
			Name   string `json:"name"`
			Total  int64  `json:"total"`
			Mode   string `json:"mode"`
			Inputs []struct {
				UserID     uuid.UUID `json:"user_id"`
				Shares     int64     `json:"shares"`
				Percentage int64     `json:"percentage"`
			} `json:"inputs"`
			Expected map[string]int64 `json:"expected"`
			Refused  bool             `json:"refused"`
		} `json:"cases"`
	}
	require.NoError(t, json.Unmarshal(raw, &doc))
	require.NotEmpty(t, doc.Cases)

	for _, c := range doc.Cases {
		t.Run(c.Name, func(t *testing.T) {
			inputs := make([]ExpenseSplitInput, 0, len(c.Inputs))
			for _, in := range c.Inputs {
				inputs = append(inputs, ExpenseSplitInput{UserID: in.UserID, Shares: in.Shares, Percentage: in.Percentage})
			}
			splits, err := BuildExpenseSplits(c.Total, uuid.Nil, c.Mode, inputs)
			if c.Refused {
				require.Error(t, err)
				return
			}
			require.NoError(t, err)
			got := map[string]int64{}
			for _, s := range splits {
				got[s.UserID.String()] = s.Amount
			}
			assert.Equal(t, c.Expected, got)
		})
	}
}

// An amount edit rescales an expense's splits; the app does the same to show
// the new shares before the edit reaches the server.
func TestRescaleSplitsMatchesSharedVectors(t *testing.T) {
	raw, err := os.ReadFile("../../../contracts/splits/rescale_vectors_v1.json")
	require.NoError(t, err)
	var doc struct {
		Cases []struct {
			Name     string              `json:"name"`
			Total    int64               `json:"total"`
			Splits   map[uuid.UUID]int64 `json:"splits"`
			Expected map[string]int64    `json:"expected"`
			Refused  bool                `json:"refused"`
		} `json:"cases"`
	}
	require.NoError(t, json.Unmarshal(raw, &doc))
	require.NotEmpty(t, doc.Cases)

	for _, c := range doc.Cases {
		t.Run(c.Name, func(t *testing.T) {
			before := make([]models.Split, 0, len(c.Splits))
			for userID, amount := range c.Splits {
				before = append(before, models.Split{UserID: userID, Amount: amount})
			}
			after, err := rescaleSplits(before, c.Total)
			if c.Refused {
				require.Error(t, err)
				return
			}
			require.NoError(t, err)
			got := map[string]int64{}
			for _, s := range after {
				got[s.UserID.String()] = s.Amount
			}
			assert.Equal(t, c.Expected, got)
		})
	}
}
