package valueobject

import "testing"

func TestLocateExtractedSource(t *testing.T) {
	const quote = "Хочу встретится с друзьями"
	const original = "Хочу встретиться с друзьями"
	const prefix = "🌿 Сегодня. "
	span, err := LocateExtractedSource(prefix+original+", а потом прочитать книгу.", quote, 3)
	if err != nil {
		t.Fatal(err)
	}
	want := SourceSpan{StartOffset: len([]rune(prefix)), EndOffset: len([]rune(prefix + original)), EntryVersion: 3}
	if span != want {
		t.Fatalf("got %+v, want %+v", span, want)
	}
	if _, err := LocateExtractedSource(original+" и "+original, quote, 3); err != errAmbiguousSource {
		t.Fatalf("expected ambiguous source, got %v", err)
	}
	if _, err := LocateExtractedSource("Сегодня буду читать книгу", quote, 3); err != errSourceNotFound {
		t.Fatalf("expected missing source, got %v", err)
	}
	if _, err := LocateSource(original, quote, 3); err != errSourceNotFound {
		t.Fatalf("verbatim lookup should remain strict, got %v", err)
	}
}
