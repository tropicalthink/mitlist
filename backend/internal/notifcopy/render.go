// Package notifcopy writes a notification's title and body in the reader's
// language from its language-neutral copy (models.NotificationCopy), with the
// app's own strings (catalog_gen.go, generated from frontend/lib/l10n) and the
// same choices as the app's inbox (frontend/lib/utils/notification_copy.dart).
package notifcopy

import (
	"math"
	"regexp"
	"strconv"
	"strings"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/moneyfmt"
)

// Render returns the title and body the app shows for c in language ("de",
// "de-AT"). ok is false when it cannot: a language the app does not have, an
// unknown template or version, or a missing parameter. The caller then keeps
// the text the server wrote.
func Render(language string, c models.NotificationCopy) (title, body string, ok bool) {
	language = baseLanguage(language)
	m, known := catalog[language]
	if !known || c.Version != 1 {
		return "", "", false
	}
	titleMessage, bodyMessage, args, ok := messagesFor(m, c, language)
	if !ok {
		return "", "", false
	}
	title, titleErr := format(titleMessage, args)
	body, bodyErr := format(bodyMessage, args)
	if titleErr != nil || bodyErr != nil {
		return "", "", false
	}
	// Which household, for someone who lives in several.
	if where := strings.TrimSpace(c.Params["where"]); where != "" {
		body = strings.TrimSuffix(body, ".") + " · " + where
	}
	return title, body, true
}

var legacyAmount = regexp.MustCompile(`^(-?\d+(?:\.\d{1,2})?) ([A-Z]{3})$`)

// money is the amount in the reader's language. Servers send minor units and
// the currency code; older ones sent only "20.00 EUR", which is read back
// into the same parts. Anything else is shown as sent.
func money(sent, minor, currency, language string) string {
	if cents, err := strconv.ParseInt(minor, 10, 64); err == nil && currency != "" {
		return moneyfmt.Format(cents, currency, language)
	}
	parts := legacyAmount.FindStringSubmatch(sent)
	if parts == nil {
		return sent
	}
	major, _ := strconv.ParseFloat(parts[1], 64)
	return moneyfmt.Format(int64(math.Round(major*100)), parts[2], language)
}

// baseLanguage maps an app language ("de", "de-AT") to its catalog key.
func baseLanguage(language string) string {
	language = strings.ToLower(strings.TrimSpace(language))
	if i := strings.IndexAny(language, "-_"); i >= 0 {
		language = language[:i]
	}
	return language
}
