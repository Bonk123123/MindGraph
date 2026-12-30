package application

import (
	"crypto/sha256"
	"encoding/binary"
	"math"
	"slices"

	"github.com/google/uuid"
)

const SemanticLayoutVersion = 1

type Layout struct {
	Version        int     `json:"version"`
	NodeSpacing    float64 `json:"node_spacing"`
	GroupGap       float64 `json:"group_gap"`
	RowWidth       float64 `json:"row_width"`
	PositionJitter float64 `json:"position_jitter"`
}

// Keep existing coordinates when adding thoughts. For a changed relationship
// between existing nodes, reconsider the target unless it is pinned.
func (g Graph) placements(previous Graph) (map[uuid.UUID]*GraphNode, []*GraphNode) {
	old := make(map[uuid.UUID]GraphNode, len(previous.Nodes))
	if previous.Layout == g.Layout {
		for _, node := range previous.Nodes {
			old[node.ID] = node
		}
	}
	edges := make(map[string]GraphEdge, len(previous.Edges))
	for _, edge := range previous.Edges {
		edges[edge.ID] = edge
	}
	for _, edge := range g.Edges {
		if edge.Type == EdgeRelation && edges[edge.ID] != edge {
			if _, exists := old[edge.SourceID]; exists {
				delete(old, edge.TargetID)
			}
		}
		delete(edges, edge.ID)
	}
	for _, removed := range edges {
		if removed.Type == EdgeRelation {
			delete(old, removed.TargetID)
		}
	}

	pins := make(map[uuid.UUID]*GraphNode)
	for i := range g.Nodes {
		node := &g.Nodes[i]
		if node.Pinned {
			pins[node.ID] = node
		}
	}
	placed := make(map[uuid.UUID]*GraphNode, len(g.Nodes))
	minimum := g.Layout.NodeSpacing * (1 - 2*g.Layout.PositionJitter)
	var pending []*GraphNode
	for i := range g.Nodes {
		node := &g.Nodes[i]
		prior, exists := old[node.ID]
		if node.Pinned {
			placed[node.ID] = node
			continue
		}
		if exists && !prior.Pinned && prior.Title == node.Title && prior.Content == node.Content &&
			slices.Equal(prior.ClusterIDs, node.ClusterIDs) && free(prior.Position, pins, minimum) {
			node.Position = prior.Position
			placed[node.ID] = node
		} else {
			pending = append(pending, node)
		}
	}
	return placed, pending
}

type link struct {
	id     uuid.UUID
	weight float64
}

func (layout Layout) place(placed map[uuid.UUID]*GraphNode, pending []*GraphNode, edges []GraphEdge, neighbors []Neighbor) {
	if len(pending) == 0 {
		return
	}
	links := make(map[uuid.UUID][]link)
	connect := func(a, b uuid.UUID, weight float64) {
		links[a] = append(links[a], link{b, weight})
		links[b] = append(links[b], link{a, weight})
	}
	for _, neighbor := range neighbors {
		connect(neighbor.SourceID, neighbor.TargetID, neighbor.Similarity)
	}
	for _, edge := range edges {
		if edge.Type == EdgeMembership {
			connect(edge.SourceID, edge.TargetID, 1)
		} else if edge.Weight > 0 {
			connect(edge.SourceID, edge.TargetID, edge.Weight)
		}
	}

	// Grow each group from its strongest available connection, regardless of
	// the order in which the thoughts were extracted.
	for len(pending) > 0 {
		var anchor *GraphNode
		index, strength := 0, 0.0
		for i, node := range pending {
			for _, candidate := range links[node.ID] {
				if neighbor := placed[candidate.id]; neighbor != nil && candidate.weight > strength {
					index, strength, anchor = i, candidate.weight, neighbor
				}
			}
		}
		node := pending[index]
		node.Position = layout.position(node, placed, anchor, strength)
		placed[node.ID] = node
		pending = slices.Delete(pending, index, index+1)
	}
}

func (layout Layout) offset(node *GraphNode) Position {
	if node.Type != NodeThought || node.Pinned {
		return Position{}
	}
	return thoughtOffset(node.ID, layout.NodeSpacing*layout.PositionJitter)
}

func (layout Layout) position(node *GraphNode, placed map[uuid.UUID]*GraphNode, anchor *GraphNode, strength float64) Position {
	spacing := layout.NodeSpacing
	center := layout.offset(node)
	if len(placed) == 0 {
		return center
	}
	// Very large manual coordinates can make a spacing-sized displacement
	// unrepresentable. Start a separate group in that case.
	if anchor != nil && (anchor.Position.X+spacing == anchor.Position.X || anchor.Position.Y+spacing == anchor.Position.Y) {
		anchor = nil
		strength = 0
	}
	if anchor != nil {
		// Avoid accumulating jitter along a chain of neighbors.
		offset := layout.offset(anchor)
		center.X += anchor.Position.X - offset.X
		center.Y += anchor.Position.Y - offset.Y
	}

	// Search outward from the closest neighbor. Separate unrelated groups
	// around the map center and rotate the starting direction for each node.
	radius := spacing + (1-strength)*layout.GroupGap
	angle := float64(len(placed)-1) * math.Pi * (3 - math.Sqrt(5))
	for {
		count := int(math.Ceil(min(64, 2*math.Pi*radius/spacing)))
		for i := range count {
			direction := angle + 2*math.Pi*float64(i)/float64(count)
			x, y := radius*math.Cos(direction), radius*math.Sin(direction)
			if anchor == nil && radius > layout.RowWidth/2 {
				x *= layout.RowWidth / (2 * radius)
			}
			point := Position{X: center.X + x, Y: center.Y + y}
			if free(point, placed, spacing*(1-2*layout.PositionJitter)) {
				return point
			}
		}
		radius += max(spacing, math.Nextafter(radius, math.Inf(1))-radius)
	}
}

func free(point Position, placed map[uuid.UUID]*GraphNode, minimum float64) bool {
	for _, other := range placed {
		dx, dy := point.X-other.Position.X, point.Y-other.Position.Y
		if dx*dx+dy*dy < minimum*minimum {
			return false
		}
	}
	return true
}

// Use independent samples from the thought ID so rebuilding a snapshot keeps the same offsets.
func thoughtOffset(id uuid.UUID, maxOffset float64) Position {
	if maxOffset == 0 {
		return Position{}
	}
	sum := sha256.Sum256(id[:])
	return Position{
		X: maxOffset * (2*float64(binary.BigEndian.Uint16(sum[:2]))/math.MaxUint16 - 1),
		Y: maxOffset * (2*float64(binary.BigEndian.Uint16(sum[2:4]))/math.MaxUint16 - 1),
	}
}
