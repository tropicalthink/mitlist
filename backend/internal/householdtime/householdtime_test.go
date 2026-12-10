package householdtime

import (
	"testing"
	"time"
)

func TestValid(t *testing.T) {
	for name, want := range map[string]bool{
		"Europe/Berlin": true, "UTC": true, "America/New_York": true,
		"": false, "Local": false, "Mars/Olympus": false, "../etc/passwd": false,
	} {
		if got := Valid(name); got != want {
			t.Errorf("Valid(%q) = %v, want %v", name, got, want)
		}
	}
}

func TestLocationFallsBackToUTC(t *testing.T) {
	if Location("Nowhere/Here") != time.UTC {
		t.Fatal("unknown zone should be UTC")
	}
	if got := Location("Asia/Tokyo").String(); got != "Asia/Tokyo" {
		t.Fatalf("Location = %s", got)
	}
}
