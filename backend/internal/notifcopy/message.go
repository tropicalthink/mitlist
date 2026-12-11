package notifcopy

import (
	"fmt"
	"strconv"
	"strings"
)

// format fills an ARB message the way the app's generated localizations do:
// {name} is the argument as given, and {name, plural, =0{…} =1{…} other{…}}
// takes the branch for the argument's number. Apostrophes are plain text, as
// the app's l10n.yaml leaves escaping off. It fails on an argument it is not
// given, so a caller never sends a message with a hole in it.
func format(message string, args map[string]string) (string, error) {
	var b strings.Builder
	for i := 0; i < len(message); {
		if message[i] != '{' {
			b.WriteByte(message[i])
			i++
			continue
		}
		end := closingBrace(message, i)
		if end < 0 {
			return "", fmt.Errorf("unbalanced brace in %q", message)
		}
		name, spec, isPlural := strings.Cut(message[i+1:end], ",")
		name = strings.TrimSpace(name)
		value, ok := args[name]
		if !ok {
			return "", fmt.Errorf("no argument %q for %q", name, message)
		}
		if !isPlural {
			b.WriteString(value)
		} else {
			branch, err := pluralBranch(spec, value)
			if err != nil {
				return "", fmt.Errorf("%q: %w", message, err)
			}
			filled, err := format(branch, args)
			if err != nil {
				return "", err
			}
			b.WriteString(filled)
		}
		i = end + 1
	}
	return b.String(), nil
}

// pluralBranch picks the branch of " plural, =0{…} =1{…} other{…}" for
// value. Only exact (=N) and other branches occur in the app's notification
// strings; the app takes an exact one first, so its locale rules never
// decide for them.
func pluralBranch(spec, value string) (string, error) {
	cases, ok := strings.CutPrefix(strings.TrimSpace(spec), "plural,")
	if !ok {
		return "", fmt.Errorf("unsupported argument format %q", spec)
	}
	n, err := strconv.Atoi(value)
	if err != nil {
		return "", fmt.Errorf("plural argument %q is not a whole number", value)
	}
	other, haveOther := "", false
	for cases = strings.TrimSpace(cases); cases != ""; cases = strings.TrimSpace(cases) {
		open := strings.IndexByte(cases, '{')
		if open < 0 {
			return "", fmt.Errorf("plural case without a message in %q", spec)
		}
		end := closingBrace(cases, open)
		if end < 0 {
			return "", fmt.Errorf("unbalanced brace in %q", spec)
		}
		selector, body := strings.TrimSpace(cases[:open]), cases[open+1:end]
		cases = cases[end+1:]
		switch {
		case selector == "other":
			other, haveOther = body, true
		case strings.HasPrefix(selector, "="):
			exact, err := strconv.Atoi(selector[1:])
			if err != nil {
				return "", fmt.Errorf("plural selector %q", selector)
			}
			if exact == n {
				return body, nil
			}
		default:
			return "", fmt.Errorf("unsupported plural selector %q", selector)
		}
	}
	if !haveOther {
		return "", fmt.Errorf("plural without other in %q", spec)
	}
	return other, nil
}

// closingBrace is the index of the brace closing the one at open, or -1.
func closingBrace(s string, open int) int {
	depth := 0
	for i := open; i < len(s); i++ {
		switch s[i] {
		case '{':
			depth++
		case '}':
			depth--
			if depth == 0 {
				return i
			}
		}
	}
	return -1
}
