// Package moneyfmt writes money the way the app does, in the reader's
// language. It imports nothing of the app, so any package can use it.
package moneyfmt

import (
	"strconv"
	"strings"
)

// Format renders an amount in minor units (cents) the way a reader of
// language writes money: "€20.00" in English, "20,00 €" in German, French and
// Spanish, "€ 20,00" in Dutch. Amounts are hundredths in every currency, as
// the app stores them; a currency without minor units shows none. An unknown
// language reads as English; a currency without a symbol shows its code.
func Format(cents int64, currency, language string) string {
	code := strings.ToUpper(strings.TrimSpace(currency))
	style, ok := moneyStyles[language]
	if !ok {
		style = moneyStyles["en"]
	}

	negative := cents < 0
	if negative {
		cents = -cents
	}
	whole, frac := cents/100, cents%100
	if ZeroDecimalCurrencies[code] {
		whole, frac = (cents+50)/100, -1
	}
	number := groupThousands(strconv.FormatInt(whole, 10), style.group)
	if frac >= 0 {
		number += style.decimal + leftPad2(frac)
	}
	sign := ""
	if negative {
		sign = "-"
	}
	if code == "" {
		return sign + number
	}

	symbol, known := currencySymbols[code]
	if !known {
		symbol = code
	}
	switch {
	case !known || postfixCurrencies[code] || style.symbolAfter:
		return sign + number + nbsp + symbol
	case style.spacedPrefix || isLetters(symbol):
		return sign + symbol + nbsp + number
	default:
		return sign + symbol + number
	}
}

const nbsp = "\u00a0"

type moneyStyle struct {
	decimal, group string
	symbolAfter    bool // "20,00 €"
	spacedPrefix   bool // "€ 20,00"
}

// moneyStyles covers validation.SupportedLanguages.
var moneyStyles = map[string]moneyStyle{
	"en": {decimal: ".", group: ","},
	"de": {decimal: ",", group: ".", symbolAfter: true},
	"es": {decimal: ",", group: ".", symbolAfter: true},
	"fr": {decimal: ",", group: "\u202f", symbolAfter: true},
	"nl": {decimal: ",", group: ".", spacedPrefix: true},
}

// The app's currency glyphs (frontend/lib/utils/format_currency.dart).
var currencySymbols = map[string]string{
	"USD": "$", "EUR": "€", "GBP": "£", "JPY": "¥", "CAD": "CA$", "AUD": "A$",
	"NZD": "NZ$", "CHF": "CHF", "CNY": "¥", "HKD": "HK$", "SGD": "S$",
	"SEK": "kr", "NOK": "kr", "DKK": "kr", "PLN": "zł", "CZK": "Kč", "HUF": "Ft",
	"INR": "₹", "BRL": "R$", "MXN": "MX$", "ZAR": "R", "KRW": "₩", "TRY": "₺",
}

// Symbols written after the amount in every language, as the app does.
var postfixCurrencies = map[string]bool{"SEK": true, "NOK": true, "DKK": true, "PLN": true, "CZK": true}

// ZeroDecimalCurrencies are the currencies the app shows without minor
// units (format_currency.dart).
var ZeroDecimalCurrencies = map[string]bool{
	"BIF": true,
	"CLP": true,
	"DJF": true,
	"GNF": true,
	"HUF": true,
	"ISK": true,
	"JPY": true,
	"KMF": true,
	"KRW": true,
	"PYG": true,
	"RWF": true,
	"UGX": true,
	"VND": true,
	"VUV": true,
	"XAF": true,
	"XOF": true,
	"XPF": true,
}

func groupThousands(digits, sep string) string {
	if len(digits) <= 3 {
		return digits
	}
	var b strings.Builder
	lead := len(digits) % 3
	if lead > 0 {
		b.WriteString(digits[:lead])
	}
	for i := lead; i < len(digits); i += 3 {
		if b.Len() > 0 {
			b.WriteString(sep)
		}
		b.WriteString(digits[i : i+3])
	}
	return b.String()
}

// isLetters reports a symbol written in Latin letters ("CHF"), which needs a
// space before the figures even where a glyph ("€") does not.
func isLetters(symbol string) bool {
	for _, r := range symbol {
		if r < 'A' || r > 'Z' {
			return false
		}
	}
	return symbol != ""
}

func leftPad2(n int64) string {
	if n < 10 {
		return "0" + strconv.FormatInt(n, 10)
	}
	return strconv.FormatInt(n, 10)
}
