package services

import (
	"strconv"

	"github.com/mitlist-app/mitlist/internal/moneyfmt"
)

// FormatMoney renders an amount in minor units (cents) the way a reader of
// language writes money (moneyfmt.Format).
func FormatMoney(cents int64, currency, language string) string {
	return moneyfmt.Format(cents, currency, language)
}

var zeroDecimalCurrencies = moneyfmt.ZeroDecimalCurrencies

func leftPad2(n int64) string {
	if n < 10 {
		return "0" + strconv.FormatInt(n, 10)
	}
	return strconv.FormatInt(n, 10)
}
