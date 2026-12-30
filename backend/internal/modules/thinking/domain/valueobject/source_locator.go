package valueobject

import (
	"errors"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"
)

var (
	errSourceNotFound  = errors.New("source quotation not found")
	errAmbiguousSource = errors.New("ambiguous source quotation")
)

func LocateSource(entryContent, sourceText string, version int) (SourceSpan, error) {
	if strings.TrimSpace(sourceText) == "" || !utf8.ValidString(sourceText) {
		return SourceSpan{}, errors.New("invalid source quotation")
	}
	start := strings.Index(entryContent, sourceText)
	if start < 0 {
		return SourceSpan{}, errSourceNotFound
	}
	if strings.Contains(entryContent[start+1:], sourceText) {
		return SourceSpan{}, errAmbiguousSource
	}
	startOffset := utf8.RuneCountInString(entryContent[:start])
	return SourceSpan{
		StartOffset:  startOffset,
		EndOffset:    startOffset + utf8.RuneCountInString(sourceText),
		EntryVersion: version,
	}, nil
}

// LocateExtractedSource prefers a verbatim quote. If a model dropped a single
// character inside a passage, recover the unique original span in rune offsets.
func LocateExtractedSource(entryContent, sourceText string, version int) (SourceSpan, error) {
	span, err := LocateSource(entryContent, sourceText, version)
	if err != errSourceNotFound {
		return span, err
	}
	quote := []rune(sourceText)
	if len(quote) < 8 {
		return SourceSpan{}, err
	}
	entry := []rune(entryContent)
	for start := 0; start+len(quote) < len(entry); start++ {
		end := start + len(quote) + 1
		if start > 0 && unicode.IsLetter(entry[start-1]) && unicode.IsLetter(quote[0]) ||
			end < len(entry) && unicode.IsLetter(entry[end]) && unicode.IsLetter(quote[len(quote)-1]) {
			continue
		}
		passage := entry[start:end]
		mismatch := 0
		for mismatch < len(quote) && passage[mismatch] == quote[mismatch] {
			mismatch++
		}
		if mismatch == 0 || mismatch == len(quote) || !slices.Equal(passage[mismatch+1:], quote[mismatch:]) {
			continue
		}
		if span.EndOffset != 0 {
			return SourceSpan{}, errAmbiguousSource
		}
		span = SourceSpan{StartOffset: start, EndOffset: end, EntryVersion: version}
	}
	if span.EndOffset == 0 {
		return SourceSpan{}, err
	}
	return span, nil
}
