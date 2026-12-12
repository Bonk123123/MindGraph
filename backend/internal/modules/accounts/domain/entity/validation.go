package entity

import (
	"net/mail"
	"strings"
	"time"
	_ "time/tzdata"
	"unicode/utf8"

	"golang.org/x/text/language"
)

func NormalizeUsername(value string) string { return strings.TrimSpace(value) }
func ValidUsername(value string) bool {
	return value != "" && utf8.ValidString(value) && utf8.RuneCountInString(value) <= maxUsernameRunes && !strings.ContainsRune(value, 0)
}

func NormalizeEmail(value string) string { return strings.ToLower(strings.TrimSpace(value)) }
func ValidEmail(value string) bool {
	address, err := mail.ParseAddress(value)
	return err == nil && address.Address == value && CanLookUpEmail(value)
}

func CanLookUpEmail(value string) bool {
	return value != "" && len(value) <= maxEmailBytes && !strings.ContainsRune(value, 0)
}

func CanCheckPassword(value string) bool {
	return value != "" && len(value) <= maxPasswordBytes
}

func ValidPassword(value string) bool {
	return CanCheckPassword(value) && utf8.RuneCountInString(value) >= minPasswordRunes
}

func NormalizeLanguage(value string) (string, bool) {
	tag, err := language.Parse(strings.TrimSpace(value))
	return tag.String(), err == nil && len(value) <= maxLanguageBytes
}

func NormalizeTimezone(value string) (string, bool) {
	zone := strings.TrimSpace(value)
	if zone == "" || zone == localTimezone || len(zone) > maxTimezoneBytes {
		return "", false
	}
	_, err := time.LoadLocation(zone)
	return zone, err == nil
}
