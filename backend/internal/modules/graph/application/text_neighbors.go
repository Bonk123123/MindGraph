package application

import (
	"math"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
)

// Manual and edited thoughts may have no vector. Use shared words only
// for pairs that cannot be compared by their embeddings.
func textNeighbors(nodes []GraphNode, pending []*GraphNode) []Neighbor {
	var needsText bool
	for _, node := range pending {
		if node.Type == NodeThought && !node.HasEmbedding {
			needsText = true
			break
		}
	}
	if !needsText {
		return nil
	}

	words := make(map[uuid.UUID]map[string]bool)
	for _, node := range nodes {
		if node.Type == NodeThought {
			words[node.ID] = terms(node.Title + " " + node.Content)
		}
	}
	var neighbors []Neighbor
	for _, node := range pending {
		if node.Type != NodeThought || node.HasEmbedding {
			continue
		}
		var best Neighbor
		for _, other := range nodes {
			if other.Type != NodeThought || other.ID == node.ID {
				continue
			}
			a, b := words[node.ID], words[other.ID]
			if len(a) > len(b) {
				a, b = b, a
			}
			var shared int
			for word := range a {
				if b[word] {
					shared++
				}
			}
			if shared == 0 {
				continue
			}
			score := float64(shared) / math.Sqrt(float64(len(a)*len(b)))
			if score > best.Similarity {
				best = Neighbor{SourceID: node.ID, TargetID: other.ID, Similarity: score}
			}
		}
		if best.Similarity > 0 {
			neighbors = append(neighbors, best)
		}
	}
	return neighbors
}

func terms(text string) map[string]bool {
	words := make(map[string]bool)
	for _, word := range strings.FieldsFunc(strings.ToLower(text), func(r rune) bool {
		return !unicode.IsLetter(r) && !unicode.IsDigit(r)
	}) {
		if utf8.RuneCountInString(word) >= 3 {
			words[word] = true
		}
	}
	return words
}
