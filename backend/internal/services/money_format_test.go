package services

import "testing"

func TestFormatMoneyWritesSymbolBeforeAmount(t *testing.T) {
	cases := []struct {
		amount   int64
		currency string
		want     string
	}{
		{2000, "EUR", "€20.00"},
		{123456, "USD", "$1,234.56"},
		{995, "GBP", "£9.95"},
		{50000, "JPY", "¥500"},
		{1200, "CHF", "CHF 12.00"},
		{-2000, "EUR", "-€20.00"},
		{2000, "", "20.00"},
	}
	for _, c := range cases {
		if got := formatMoney(c.amount, c.currency); got != c.want {
			t.Errorf("formatMoney(%d, %q) = %q, want %q", c.amount, c.currency, got, c.want)
		}
	}
}
