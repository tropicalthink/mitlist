package sse

import (
	"encoding/json"
	"testing"
	"time"
)

func shoppingHub(t *testing.T) (*Hub, *time.Time) {
	t.Helper()
	h := New()
	now := time.Date(2026, 12, 11, 18, 0, 0, 0, time.UTC)
	h.shopping.now = func() time.Time { return now }
	return h, &now
}

func readShopping(t *testing.T, ch chan []byte) []ShoppingPerson {
	t.Helper()
	select {
	case raw := <-ch:
		var ev struct {
			Type    string `json:"type"`
			Payload struct {
				Shoppers []ShoppingPerson `json:"shoppers"`
			} `json:"payload"`
		}
		if err := json.Unmarshal(raw, &ev); err != nil {
			t.Fatal(err)
		}
		if ev.Type != ShoppingEventType {
			t.Fatalf("event type %q", ev.Type)
		}
		return ev.Payload.Shoppers
	case <-time.After(time.Second):
		t.Fatal("no shopping event")
		return nil
	}
}

func TestShopping_StartTellsTheHouseholdOnly(t *testing.T) {
	h, _ := shoppingHub(t)
	home := h.Subscribe("home", "sam")
	elsewhere := h.Subscribe("elsewhere", "kim")

	h.SetShopping("home", "alex", []string{"l2", "l1", "l1"})

	got := readShopping(t, home)
	if len(got) != 1 || got[0].UserID != "alex" || len(got[0].ListIDs) != 2 || got[0].ListIDs[0] != "l1" {
		t.Fatalf("shoppers %+v", got)
	}
	if got[0].StaleIn != int(ShoppingStaleAfter/time.Second) {
		t.Fatalf("stale_in %d", got[0].StaleIn)
	}
	select {
	case raw := <-elsewhere:
		t.Fatalf("another household heard it: %s", raw)
	default:
	}
}

func TestShopping_EndAndStaleTripsGo(t *testing.T) {
	h, now := shoppingHub(t)
	home := h.Subscribe("home", "sam")
	h.SetShopping("home", "alex", []string{"l1"})
	h.SetShopping("home", "jo", []string{"l1"})
	readShopping(t, home)
	readShopping(t, home)

	h.EndShopping("home", "alex")
	if got := readShopping(t, home); len(got) != 1 || got[0].UserID != "jo" {
		t.Fatalf("after end %+v", got)
	}
	h.EndShopping("home", "alex")
	select {
	case raw := <-home:
		t.Fatalf("ending a trip that was over told again: %s", raw)
	default:
	}

	*now = now.Add(ShoppingStaleAfter - time.Second)
	if got := h.Shoppers("home"); len(got) != 1 || got[0].StaleIn != 1 {
		t.Fatalf("before stale %+v", got)
	}
	*now = now.Add(time.Second)
	if got := h.Shoppers("home"); len(got) != 0 {
		t.Fatalf("a stale trip still shows: %+v", got)
	}
	if len(h.shopping.byGroup) != 0 {
		t.Fatal("a stale trip is still held in memory")
	}
}

func TestShopping_AWordFromTheTripKeepsItUp(t *testing.T) {
	h, now := shoppingHub(t)
	h.SetShopping("home", "alex", []string{"l1"})
	*now = now.Add(10 * time.Minute)
	h.SetShopping("home", "alex", []string{"l1"})
	*now = now.Add(10 * time.Minute)
	if got := h.Shoppers("home"); len(got) != 1 {
		t.Fatal("a trip still speaking went stale")
	}
}

func TestShopping_NoListsEndsTheTrip(t *testing.T) {
	h, _ := shoppingHub(t)
	h.SetShopping("home", "alex", []string{"l1"})
	h.SetShopping("home", "alex", nil)
	if got := h.Shoppers("home"); len(got) != 0 {
		t.Fatalf("shoppers %+v", got)
	}
}
