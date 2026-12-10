package services

import "testing"

func TestFormatMoneyWritesAmountsTheWayTheReaderDoes(t *testing.T) {
	cases := []struct {
		cents    int64
		currency string
		language string
		want     string
	}{
		{2000, "EUR", "en", "€20.00"},
		{2000, "EUR", "de", "20,00\u00a0€"},
		{2000, "EUR", "fr", "20,00\u00a0€"},
		{2000, "EUR", "es", "20,00\u00a0€"},
		{2000, "EUR", "nl", "€\u00a020,00"},
		{2000, "EUR", "", "€20.00"},
		{123456789, "USD", "en", "$1,234,567.89"},
		{123456789, "EUR", "fr", "1\u202f234\u202f567,89\u00a0€"},
		{-505, "GBP", "en", "-£5.05"},
		{150000, "JPY", "en", "¥1,500"},
		{2000, "SEK", "en", "20.00\u00a0kr"},
		{2000, "XYZ", "en", "20.00\u00a0XYZ"},
		{2000, "", "de", "20,00"},
		{1200, "CHF", "en", "CHF\u00a012.00"},
		{1200, "CHF", "de", "12,00\u00a0CHF"},
	}
	for _, c := range cases {
		if got := FormatMoney(c.cents, c.currency, c.language); got != c.want {
			t.Errorf("FormatMoney(%d, %q, %q) = %q, want %q", c.cents, c.currency, c.language, got, c.want)
		}
	}
}
