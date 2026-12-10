package services

import (
	"strconv"
	"strings"
)

// moneySymbols are the currency signs written before an amount in notification
// text. Other codes are written as the code and a space ("CHF 12.00").
var moneySymbols = map[string]string{
	"EUR": "€", "USD": "$", "GBP": "£", "JPY": "¥", "CNY": "¥", "INR": "₹",
	"KRW": "₩", "TRY": "₺", "CAD": "CA$", "AUD": "A$", "NZD": "NZ$",
	"HKD": "HK$", "SGD": "S$", "BRL": "R$", "MXN": "MX$",
}

var zeroDecimalCurrencies = map[string]bool{
	"BIF": true, "CLP": true, "DJF": true, "GNF": true, "HUF": true, "ISK": true,
	"JPY": true, "KMF": true, "KRW": true, "PYG": true, "RWF": true, "UGX": true,
	"VND": true, "VUV": true, "XAF": true, "XOF": true, "XPF": true,
}

// formatMoney writes a minor-unit amount for server-rendered text (push and
// email fallbacks): "€20.00", "CHF 12.00". Apps localise it themselves from
// the copy params "amount_minor" and "currency".
func formatMoney(amount int64, currency string) string {
	code := strings.ToUpper(strings.TrimSpace(currency))
	sign := ""
	if amount < 0 {
		sign = "-"
		amount = -amount
	}
	digits := 2
	if zeroDecimalCurrencies[code] {
		digits = 0
	}
	value := groupThousands(strconv.FormatFloat(float64(amount)/100, 'f', digits, 64))
	if code == "" {
		return sign + value
	}
	if symbol, ok := moneySymbols[code]; ok {
		return sign + symbol + value
	}
	return sign + code + " " + value
}

func groupThousands(s string) string {
	whole, frac, hasFrac := strings.Cut(s, ".")
	var b strings.Builder
	for i, r := range whole {
		if i > 0 && (len(whole)-i)%3 == 0 {
			b.WriteByte(',')
		}
		b.WriteRune(r)
	}
	if hasFrac {
		b.WriteByte('.')
		b.WriteString(frac)
	}
	return b.String()
}
