package application

import (
	"crypto/sha256"
	"encoding/binary"
	"math"

	"github.com/google/uuid"
)

type Layout struct {
	NodeSpacing    float64 `json:"node_spacing"`
	GroupGap       float64 `json:"group_gap"`
	RowWidth       float64 `json:"row_width"`
	PositionJitter float64 `json:"position_jitter"`
}

type group struct {
	cluster *GraphNode
	members []*GraphNode
}

// place arranges clusters and thoughts in groups, then offsets individual thoughts.
// The order of the input nodes determines the order within each group.
func (layout Layout) place(nodes []GraphNode) {
	var groups []*group
	byCluster := make(map[uuid.UUID]*group)
	for i := range nodes {
		node := &nodes[i]
		if node.Type == NodeCluster {
			g := &group{cluster: node}
			groups = append(groups, g)
			byCluster[node.ID] = g
		}
	}
	unclustered := &group{}
	for i := range nodes {
		node := &nodes[i]
		if node.Type != NodeThought {
			continue
		}
		g := unclustered
		if len(node.ClusterIDs) > 0 {
			if cluster := byCluster[node.ClusterIDs[0]]; cluster != nil {
				g = cluster
			}
		}
		g.members = append(g.members, node)
	}
	if len(unclustered.members) > 0 {
		groups = append(groups, unclustered)
	}

	var x, y, rowHeight float64
	maxOffset := layout.NodeSpacing * layout.PositionJitter
	for _, g := range groups {
		columns := max(1, int(math.Ceil(math.Sqrt(float64(len(g.members))))))
		width := float64(columns) * layout.NodeSpacing
		if x > 0 && x+width > layout.RowWidth {
			x = 0
			y += rowHeight + layout.GroupGap
			rowHeight = 0
		}
		memberY := y
		if g.cluster != nil {
			g.cluster.Position = Position{X: x + float64(columns-1)*layout.NodeSpacing/2, Y: y}
			memberY += layout.NodeSpacing
		}
		for i, member := range g.members {
			offset := thoughtOffset(member.ID, maxOffset)
			member.Position = Position{
				X: x + float64(i%columns)*layout.NodeSpacing + offset.X,
				Y: memberY + float64(i/columns)*layout.NodeSpacing + offset.Y,
			}
		}
		memberRows := (len(g.members) + columns - 1) / columns
		rowHeight = max(rowHeight, memberY-y+float64(memberRows)*layout.NodeSpacing)
		x += width + layout.GroupGap
	}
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
