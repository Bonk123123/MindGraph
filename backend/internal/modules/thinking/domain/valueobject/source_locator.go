package valueobject

import (
	"errors"
	"strings"
	"unicode/utf8"
)

func LocateSource(entryContent, sourceText string, version int) (SourceSpan, error) {
	if strings.TrimSpace(sourceText) == "" || !utf8.ValidString(sourceText) {
		return SourceSpan{}, errors.New("invalid source quotation")
	}
	start := strings.Index(entryContent, sourceText)
	if start < 0 {
		return SourceSpan{}, errors.New("source quotation not found")
	}
	if strings.Contains(entryContent[start+1:], sourceText) {
		return SourceSpan{}, errors.New("ambiguous source quotation")
	}
	startOffset := utf8.RuneCountInString(entryContent[:start])
	return SourceSpan{
		StartOffset:  startOffset,
		EndOffset:    startOffset + utf8.RuneCountInString(sourceText),
		EntryVersion: version,
	}, nil
}
