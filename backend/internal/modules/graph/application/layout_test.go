package application

import (
	"math"
	"testing"

	"github.com/google/uuid"
)

func TestSemanticLayout(t *testing.T) {
	layout := Layout{Version: SemanticLayoutVersion, NodeSpacing: 180, GroupGap: 180, RowWidth: 1800}
	nodes := []GraphNode{
		{ID: uuid.New(), Type: NodeThought, HasEmbedding: true},
		{ID: uuid.New(), Type: NodeThought, HasEmbedding: true},
		{ID: uuid.New(), Type: NodeThought, HasEmbedding: true},
	}
	neighbors := []Neighbor{
		{SourceID: nodes[0].ID, TargetID: nodes[1].ID, Similarity: 0.1},
		{SourceID: nodes[0].ID, TargetID: nodes[2].ID, Similarity: 0.95},
	}
	graph := Graph{Nodes: nodes, Layout: layout}
	placed, pending := graph.placements(Graph{})
	layout.place(placed, pending, nil, neighbors)
	distance := func(i, j int) float64 {
		a, b := nodes[i].Position, nodes[j].Position
		return math.Hypot(a.X-b.X, a.Y-b.Y)
	}
	if distance(0, 2) >= distance(0, 1) || distance(0, 2) < layout.NodeSpacing {
		t.Fatalf("expected the most similar thought closest to the first: %+v", nodes)
	}

	previous := graph
	graph.Nodes = append(graph.Nodes, GraphNode{ID: uuid.New(), Type: NodeThought, HasEmbedding: true})
	placed, pending = graph.placements(previous)
	if len(pending) != 1 || pending[0].ID != graph.Nodes[3].ID {
		t.Fatal("adding one thought should only lay out that thought")
	}
	layout.place(placed, pending, nil, []Neighbor{{SourceID: graph.Nodes[3].ID, TargetID: nodes[0].ID, Similarity: 1}})
	for _, node := range nodes {
		if node.Position == graph.Nodes[3].Position {
			t.Fatal("new thought overlaps an existing node")
		}
	}
}

func TestSemanticLayoutKeepsPinsOnUpgrade(t *testing.T) {
	pin := Position{X: 1000, Y: -500}
	previous := Graph{Nodes: []GraphNode{
		{ID: uuid.New(), Type: NodeThought, Title: "Планы на отпуск", Pinned: true, Position: pin},
		{ID: uuid.New(), Type: NodeThought, Title: "ОТПУСК", Position: Position{X: 180}},
	}}
	graph := Graph{
		Nodes:  append([]GraphNode(nil), previous.Nodes...),
		Layout: Layout{Version: SemanticLayoutVersion, NodeSpacing: 180, GroupGap: 180, RowWidth: 1800},
	}
	if err := applyPositions(graph.Nodes, previous.Nodes, nil); err != nil {
		t.Fatal(err)
	}
	placed, pending := graph.placements(previous)
	graph.Layout.place(placed, pending, nil, textNeighbors(graph.Nodes, pending))
	if graph.Nodes[0].Position != pin || !graph.Nodes[0].Pinned {
		t.Fatal("layout upgrade moved the pinned thought")
	}
	position := graph.Nodes[1].Position
	if math.Hypot(position.X-pin.X, position.Y-pin.Y) > 240 {
		t.Fatalf("manual thought should be near the pinned thought: %+v", position)
	}
}
