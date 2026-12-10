package householdtime

import "testing"

func BenchmarkLocation(b *testing.B) {
	b.ReportAllocs()
	for i := 0; i < b.N; i++ {
		if Location("Europe/Berlin") == nil {
			b.Fatal("no location")
		}
	}
}
