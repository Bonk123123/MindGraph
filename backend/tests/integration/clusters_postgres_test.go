package integration

import (
	"context"
	"errors"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	app "MindGraph/internal/bootstrap/api"
	apppostgres "MindGraph/internal/bootstrap/postgres"
	cluster "MindGraph/internal/modules/clustering/application/contract"
	graph "MindGraph/internal/modules/graph/application"
	graphhttp "MindGraph/internal/modules/graph/delivery/http"
	journalcommand "MindGraph/internal/modules/journal/application/command"
	journal "MindGraph/internal/modules/journal/domain/entity"
	journalpostgres "MindGraph/internal/modules/journal/infrastructure/postgres"
	processingservice "MindGraph/internal/modules/thinking/application/service"
	thought "MindGraph/internal/modules/thinking/domain/entity"
	extraction "MindGraph/internal/modules/thinking/domain/job"
	semantic "MindGraph/internal/modules/thinking/domain/semantic/entity"
	thoughtvalue "MindGraph/internal/modules/thinking/domain/valueobject"
	semanticpostgres "MindGraph/internal/modules/thinking/infrastructure/postgres"
	thoughtpostgres "MindGraph/internal/modules/thinking/infrastructure/postgres"
)

func TestExtractionClustersPostgres(t *testing.T) {
	dsn := os.Getenv("MINDGRAPH_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set MINDGRAPH_TEST_DATABASE_URL to a test database with migrations applied")
	}
	ctx := t.Context()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	api, err := app.NewAPIHandler(db)
	if err != nil {
		t.Fatal(err)
	}

	newUser := func() (uuid.UUID, string) {
		t.Helper()
		access := register(t, api, uuid.NewString()+"@example.test").AccessToken
		id := decode[profileResponse](t, send(t, api, http.MethodGet, "/users/me", access, "", http.StatusOK)).ID
		t.Cleanup(func() {
			if _, err := db.Exec(context.Background(), "DELETE FROM users WHERE id = $1", id); err != nil {
				t.Error(err)
			}
		})
		return id, access
	}
	newThought := func(entry *journal.Entry, model string, vector []float32) (*thought.Thought, semantic.ThoughtEmbedding) {
		t.Helper()
		span := thoughtvalue.SourceSpan{StartOffset: 0, EndOffset: 4, EntryVersion: entry.Version}
		value, err := thought.NewAIThought(entry.UserID, entry.ID, "Go notes", "note", thought.ThoughtIdea, span)
		if err != nil {
			t.Fatal(err)
		}
		return value, semantic.ThoughtEmbedding{
			ThoughtID: value.ID, Embedding: semantic.Embedding{Model: model, Vector: vector}, CreatedAt: time.Now(),
		}
	}
	newEntry := func(userID uuid.UUID) *journal.Entry {
		t.Helper()
		entry, err := journal.NewEntry(userID, "note")
		if err != nil {
			t.Fatal(err)
		}
		return entry
	}
	seed := func(userID uuid.UUID, model string, vector []float32) uuid.UUID {
		t.Helper()
		entry := newEntry(userID)
		if err := journalpostgres.NewEntryRepository(db).Create(ctx, entry); err != nil {
			t.Fatal(err)
		}
		value, embedding := newThought(entry, model, vector)
		if err := thoughtpostgres.NewThoughtRepository(db).Insert(ctx, value); err != nil {
			t.Fatal(err)
		}
		if err := semanticpostgres.NewThoughtEmbeddingRepository(db).SaveAll(ctx, []semantic.ThoughtEmbedding{embedding}); err != nil {
			t.Fatal(err)
		}
		return value.ID
	}
	extract := func(userID uuid.UUID, vector []float32) (*extraction.ProcessingJob, *thought.Thought, semantic.ThoughtEmbedding) {
		t.Helper()
		create := journalcommand.NewCreateEntryHandler(apppostgres.NewEntryStore(db))
		entry, err := create.Execute(ctx, journalcommand.CreateEntryCommand{UserID: userID, Content: "note"})
		if err != nil {
			t.Fatal(err)
		}
		var id uuid.UUID
		token := uuid.New()
		err = db.QueryRow(ctx, `
			UPDATE processing_jobs
			SET status = 'running', lock_token = $2, locked_until = now() + interval '2 minutes'
			WHERE entry_id = $1 RETURNING id
		`, entry.ID, token).Scan(&id)
		if err != nil {
			t.Fatal(err)
		}
		value, embedding := newThought(entry, "fixture", vector)
		job := &extraction.ProcessingJob{ID: id, UserID: userID, EntryID: entry.ID, EntryVersion: entry.Version, LockToken: &token}
		return job, value, embedding
	}

	owner, access := newUser()
	other, otherAccess := newUser()
	closeID := seed(owner, "fixture", []float32{0.8, 0.6})
	weakerID := seed(owner, "fixture", []float32{0.72, 0.694})
	seed(owner, "fixture", []float32{1, 0, 0})
	otherModelID := seed(owner, "different-model", []float32{1, 0})
	foreignID := seed(other, "fixture", []float32{1, 0})
	job, fresh, embedding := extract(owner, []float32{1, 0})

	calls := 0
	providerError := errors.New("model unavailable")
	uow := processingservice.NewExtraction(apppostgres.NewExtractionTransactions(db), clusterAnalyzerFunc(func(ctx context.Context, candidates []cluster.Candidate) (cluster.Analysis, error) {
		var unlocked bool
		err := db.QueryRow(ctx, "SELECT pg_try_advisory_xact_lock(hashtextextended('graph.snapshot:' || $1::text, 0))", owner.String()).Scan(&unlocked)
		if err != nil || !unlocked {
			t.Errorf("analysis ran while the graph transaction was locked: %v", err)
		}
		calls++
		var ids []uuid.UUID
		for _, candidate := range candidates {
			ids = append(ids, candidate.ID)
			if candidate.Title != "Go notes" || candidate.Content != "note" {
				t.Errorf("unexpected candidate text: %+v", candidate)
			}
		}
		if !slices.Equal(ids, []uuid.UUID{closeID, weakerID, fresh.ID}) {
			t.Errorf("candidate IDs = %v", ids)
		}
		if calls == 1 {
			return cluster.Analysis{}, providerError
		}
		return cluster.Analysis{ShouldCreate: true, Title: "Go", Description: "Learning Go"}, nil
	}))
	save := func(job *extraction.ProcessingJob, value *thought.Thought, embedding semantic.ThoughtEmbedding) error {
		return uow.SaveExtraction(ctx, job, []*thought.Thought{value}, []semantic.ThoughtEmbedding{embedding})
	}
	if err := save(job, fresh, embedding); !errors.Is(err, providerError) {
		t.Fatalf("failed analysis returned %v", err)
	}
	var persisted bool
	if err := db.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM thoughts WHERE id = $1)", fresh.ID).Scan(&persisted); err != nil || persisted {
		t.Fatalf("failed analysis persisted thought: %v, error: %v", persisted, err)
	}
	if err := db.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM graph_snapshots WHERE user_id = $1)", owner).Scan(&persisted); err != nil || persisted {
		t.Fatalf("failed analysis persisted graph: %v, error: %v", persisted, err)
	}
	if err := save(job, fresh, embedding); err != nil {
		t.Fatal(err)
	}
	entry, err := journalpostgres.NewEntryRepository(db).GetByID(ctx, owner, job.EntryID)
	if err != nil || entry.Status != journal.EntryProcessed {
		t.Fatalf("entry after extraction = %+v, error %v", entry, err)
	}

	readGraph := func(userID uuid.UUID, token string) graphhttp.Response {
		t.Helper()
		var saved graphhttp.Response
		if err := db.QueryRow(ctx, "SELECT graph FROM graph_snapshots WHERE user_id = $1", userID).Scan(&saved); err != nil {
			t.Fatal("snapshot must exist before GET /graph:", err)
		}
		value := decode[graphhttp.Response](t, send(t, api, http.MethodGet, "/graph", token, "", http.StatusOK))
		if !reflect.DeepEqual(saved, value) {
			t.Fatalf("GET /graph differs from the snapshot: %+v", value)
		}
		return value
	}
	initialGraph := readGraph(owner, access)
	if len(initialGraph.Nodes) != 6 || len(initialGraph.Edges) != 4 {
		t.Fatalf("expected 5 thought nodes, 1 cluster node and 4 edges: %+v", initialGraph)
	}
	nodes := make(map[uuid.UUID]graphhttp.NodeResponse)
	positions := make(map[graphhttp.PositionResponse]bool)
	for _, node := range initialGraph.Nodes {
		if node.ID == foreignID || node.ClusterIDs == nil || positions[node.Position] {
			t.Fatalf("unexpected node or overlapping layout: %+v", node)
		}
		if (node.Type == graph.NodeThought && node.Content != "note") ||
			(node.Type == graph.NodeCluster && node.Content != "Learning Go") {
			t.Fatalf("unexpected node content: %+v", node)
		}
		nodes[node.ID] = node
		positions[node.Position] = true
	}
	edgeCounts := make(map[graph.GraphEdgeType]int)
	for _, edge := range initialGraph.Edges {
		if nodes[edge.SourceID].ID == uuid.Nil || nodes[edge.TargetID].ID == uuid.Nil {
			t.Fatalf("edge with a missing endpoint: %+v", edge)
		}
		edgeCounts[edge.Type]++
	}
	if edgeCounts[graph.EdgeRelation] != 1 || edgeCounts[graph.EdgeMembership] != 3 {
		t.Fatalf("unexpected edge counts: %+v", edgeCounts)
	}

	checkCluster := func(wantCount int, wantX, wantY float64) {
		t.Helper()
		var count int
		var title, description string
		var x, y float64
		err := db.QueryRow(ctx, `
			SELECT title, description, (centroid::real[])[1], (centroid::real[])[2],
				(SELECT count(*) FROM cluster_memberships WHERE cluster_id = c.id)
			FROM clusters c WHERE c.user_id = $1
		`, owner).Scan(&title, &description, &x, &y, &count)
		if err != nil || title != "Go" || description != "Learning Go" ||
			count != wantCount || math.Abs(x-wantX) > 0.0001 || math.Abs(y-wantY) > 0.0001 {
			t.Fatalf("cluster %q %q: centroid [%g, %g], %d participants, error %v", title, description, x, y, count, err)
		}
	}
	checkCluster(3, 2.52/3, 1.294/3)
	var relations int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM relations WHERE $1 IN (source_id, target_id)", fresh.ID).Scan(&relations); err != nil || relations != 1 {
		t.Fatalf("thought has %d relations, error %v", relations, err)
	}

	job, next, nextEmbedding := extract(owner, []float32{0.9, 0.2})
	if err := save(job, next, nextEmbedding); err != nil {
		t.Fatal(err)
	}
	refreshed := readGraph(owner, access)
	if len(refreshed.Nodes) != 7 || !slices.ContainsFunc(refreshed.Edges, func(edge graphhttp.EdgeResponse) bool {
		return edge.Type == graph.EdgeMembership && edge.SourceID == next.ID
	}) {
		t.Fatalf("new thought or membership missing from graph: %+v", refreshed)
	}
	checkCluster(4, 3.42/4, 1.494/4)
	if calls != 2 {
		t.Fatalf("model called %d times", calls)
	}
	nextPath := "/thoughts/" + next.ID.String()
	manualLink := fmt.Sprintf(`{"source_id":"%s","target_id":"%s","similarity":0.8}`, next.ID, otherModelID)
	manualID := decode[relationResponse](t, send(t, api, http.MethodPost, "/relations", access, manualLink, http.StatusCreated)).ID
	send(t, api, http.MethodPatch, nextPath, access, `{"importance":0.2}`, http.StatusOK)
	checkCluster(4, 3.42/4, 1.494/4)

	send(t, api, http.MethodPatch, nextPath, access, `{"title":"Updated thought"}`, http.StatusOK)
	if err := db.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM thought_embeddings WHERE thought_id = $1)", next.ID).Scan(&persisted); err != nil || persisted {
		t.Fatalf("edited thought still has an embedding: %v, error: %v", persisted, err)
	}
	editedNext := readGraph(owner, access)
	if !slices.ContainsFunc(editedNext.Edges, func(edge graphhttp.EdgeResponse) bool { return edge.ID == manualID.String() }) {
		t.Fatal("editing the thought removed its manual relation")
	}
	if slices.ContainsFunc(editedNext.Edges, func(edge graphhttp.EdgeResponse) bool {
		return edge.ID != manualID.String() && (edge.SourceID == next.ID || edge.TargetID == next.ID)
	}) {
		t.Fatalf("edited thought still has a derived edge: %+v", editedNext.Edges)
	}
	send(t, api, http.MethodDelete, nextPath, access, "", http.StatusNoContent)
	checkCluster(3, 2.52/3, 1.294/3)

	type clusterBody struct {
		ID          uuid.UUID `json:"id"`
		Title       string    `json:"title"`
		Description string    `json:"description"`
		Importance  float64   `json:"importance"`
		Centroid    []float32 `json:"centroid"`
	}
	type memberBody struct {
		ThoughtID uuid.UUID `json:"thought_id"`
		Title     string    `json:"title"`
		Content   string    `json:"content"`
	}
	list := decode[[]clusterBody](t, send(t, api, http.MethodGet, "/clusters", access, "", http.StatusOK))
	if len(list) != 1 || list[0].ID == uuid.Nil || list[0].Title != "Go" || len(list[0].Centroid) != 2 {
		t.Fatalf("unexpected owner clusters: %+v", list)
	}
	foreignList := decode[[]clusterBody](t, send(t, api, http.MethodGet, "/clusters", otherAccess, "", http.StatusOK))
	if foreignList == nil || len(foreignList) != 0 {
		t.Fatalf("unexpected foreign clusters: %+v", foreignList)
	}
	path := "/clusters/" + list[0].ID.String()
	membersPath := path + "/thoughts"
	removePath := membersPath + "/" + weakerID.String()
	patch := `{"title":"  Go practice  ","description":"Concurrency notes","importance":0}`
	send(t, api, http.MethodGet, path, otherAccess, "", http.StatusNotFound)
	send(t, api, http.MethodPatch, path, otherAccess, patch, http.StatusNotFound)
	send(t, api, http.MethodDelete, path, otherAccess, "", http.StatusNotFound)
	send(t, api, http.MethodGet, membersPath, otherAccess, "", http.StatusNotFound)
	send(t, api, http.MethodDelete, removePath, otherAccess, "", http.StatusNotFound)
	send(t, api, http.MethodGet, "/clusters/invalid", access, "", http.StatusBadRequest)
	send(t, api, http.MethodDelete, membersPath+"/invalid", access, "", http.StatusBadRequest)
	for _, invalid := range []string{`{}`, `{"title":" "}`, `{"description":"\u0000"}`, `{"importance":1.1}`, `{"centroid":[1,0]}`} {
		send(t, api, http.MethodPatch, path, access, invalid, http.StatusBadRequest)
	}
	updated := decode[clusterBody](t, send(t, api, http.MethodPatch, path, access, patch, http.StatusOK))
	if updated.Title != "Go practice" || updated.Description != "Concurrency notes" || updated.Importance != 0 {
		t.Fatalf("update returned %+v", updated)
	}
	members := decode[[]memberBody](t, send(t, api, http.MethodGet, membersPath, access, "", http.StatusOK))
	if len(members) != 3 || !slices.ContainsFunc(members, func(m memberBody) bool {
		return m.ThoughtID == weakerID && m.Title == "Go notes" && m.Content == "note"
	}) {
		t.Fatalf("unexpected members: %+v", members)
	}
	send(t, api, http.MethodDelete, removePath, access, "", http.StatusNoContent)
	send(t, api, http.MethodDelete, removePath, access, "", http.StatusNotFound)
	send(t, api, http.MethodGet, "/thoughts/"+weakerID.String(), access, "", http.StatusOK)
	got := decode[clusterBody](t, send(t, api, http.MethodGet, path, access, "", http.StatusOK))
	if got.Title != updated.Title || len(got.Centroid) != 2 ||
		math.Abs(float64(got.Centroid[0])-0.9) > 0.0001 || math.Abs(float64(got.Centroid[1])-0.3) > 0.0001 {
		t.Fatalf("cluster after removing a member: %+v", got)
	}
	send(t, api, http.MethodDelete, path, access, "", http.StatusNoContent)
	send(t, api, http.MethodGet, path, access, "", http.StatusNotFound)
	send(t, api, http.MethodGet, "/thoughts/"+fresh.ID.String(), access, "", http.StatusOK)
	withoutCluster := readGraph(owner, access)
	if len(withoutCluster.Nodes) != 5 || slices.ContainsFunc(withoutCluster.Edges, func(edge graphhttp.EdgeResponse) bool {
		return edge.Type == graph.EdgeMembership || edge.SourceID == next.ID || edge.TargetID == next.ID
	}) {
		t.Fatalf("stale cluster or thought in the graph: %+v", withoutCluster)
	}

	// Data created before snapshots are available on the first read.
	legacy := decode[graphhttp.Response](t, send(t, api, http.MethodGet, "/graph", otherAccess, "", http.StatusOK))
	if len(legacy.Nodes) != 1 || legacy.Nodes[0].ID != foreignID || legacy.Nodes[0].Content != "note" ||
		legacy.Edges == nil || len(legacy.Edges) != 0 {
		t.Fatalf("unexpected legacy graph: %+v", legacy)
	}
	const stripContent = `
		UPDATE graph_snapshots SET graph = jsonb_build_object(
			'nodes', jsonb_build_array((graph->'nodes'->0) - 'content'), 'edges', graph->'edges'
		)
		WHERE user_id = $1
	`
	if _, err := db.Exec(ctx, stripContent, other); err != nil {
		t.Fatal(err)
	}
	rebuilt := decode[graphhttp.Response](t, send(t, api, http.MethodGet, "/graph", otherAccess, "", http.StatusOK))
	if !reflect.DeepEqual(rebuilt, legacy) {
		t.Fatalf("old snapshot was not rebuilt with content: %+v", rebuilt)
	}
	readGraph(other, otherAccess)
	entryPath := createEntry(t, api, otherAccess, "Manual")
	manual := decode[thoughtResponse](t, send(t, api, http.MethodPost, entryPath+"/thoughts", otherAccess,
		`{"title":"Manual","content":"Manual","type":"idea","source_start":0,"source_end":6}`, http.StatusCreated))
	manualPath := "/thoughts/" + manual.ID.String()
	send(t, api, http.MethodPatch, manualPath, otherAccess, `{"title":"Edited","content":"Edited thought text"}`, http.StatusOK)
	linkPayload := fmt.Sprintf(`{"source_id":"%s","target_id":"%s","similarity":0.8}`, manual.ID, foreignID)
	link := decode[relationResponse](t, send(t, api, http.MethodPost, "/relations", otherAccess, linkPayload, http.StatusCreated))
	linkPath := "/relations/" + link.ID.String()
	send(t, api, http.MethodPatch, linkPath, otherAccess, `{"similarity":0.9}`, http.StatusOK)
	edited := readGraph(other, otherAccess)
	if len(edited.Nodes) != 2 || !slices.ContainsFunc(edited.Nodes, func(node graphhttp.NodeResponse) bool {
		return node.ID == manual.ID && node.Title == "Edited" && node.Content == "Edited thought text"
	}) || len(edited.Edges) != 1 || edited.Edges[0].ID != link.ID.String() || edited.Edges[0].Weight != 0.9 {
		t.Fatalf("manual changes missing from graph: %+v", edited)
	}
	send(t, api, http.MethodDelete, linkPath, otherAccess, "", http.StatusNoContent)
	if updated := readGraph(other, otherAccess); len(updated.Edges) != 0 {
		t.Fatalf("deleted edge still present: %+v", updated.Edges)
	}

	start := make(chan struct{})
	created := make(chan int, 1)
	go func() {
		<-start
		req := httptest.NewRequest(http.MethodPost, "/relations", strings.NewReader(linkPayload))
		req.Header.Set("Authorization", "Bearer "+otherAccess)
		rec := httptest.NewRecorder()
		api.ServeHTTP(rec, req)
		created <- rec.Code
	}()
	close(start)
	send(t, api, http.MethodDelete, manualPath, otherAccess, "", http.StatusNoContent)
	if status := <-created; status != http.StatusCreated && status != http.StatusNotFound {
		t.Fatalf("relation creation during thought deletion returned %d", status)
	}
	if updated := readGraph(other, otherAccess); len(updated.Nodes) != 1 || len(updated.Edges) != 0 {
		t.Fatalf("concurrent relation write and thought deletion left an inconsistent graph: %+v", updated)
	}
}

type clusterAnalyzerFunc func(context.Context, []cluster.Candidate) (cluster.Analysis, error)

func (f clusterAnalyzerFunc) Analyze(ctx context.Context, candidates []cluster.Candidate) (cluster.Analysis, error) {
	return f(ctx, candidates)
}
