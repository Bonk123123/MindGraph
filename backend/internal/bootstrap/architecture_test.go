package bootstrap

import (
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

func TestDependencyDirection(t *testing.T) {
	const root = "../.."
	contextImports := make(map[string]map[string]bool)
	check := func(name string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(name, ".go") || strings.HasSuffix(name, "_test.go") {
			return nil
		}
		file, err := parser.ParseFile(token.NewFileSet(), filepath.Join(root, name), nil, parser.ImportsOnly)
		if err != nil {
			return err
		}
		for _, spec := range file.Imports {
			importPath, err := strconv.Unquote(spec.Path.Value)
			if err != nil {
				return err
			}
			dependency, ok := strings.CutPrefix(importPath, "MindGraph/internal/")
			source := strings.TrimPrefix(path.Dir(name), "internal/")
			if ok {
				recordContextImport(contextImports, source, dependency)
			}
			if (ok && !allowsDependency(source, dependency)) || (!ok && !allowsExternalDependency(source, importPath)) {
				t.Errorf("%s depends on %s", name, importPath)
			}
		}
		return nil
	}
	for _, directory := range []string{"cmd", "internal"} {
		if err := fs.WalkDir(os.DirFS(root), directory, check); err != nil {
			t.Fatal(err)
		}
	}
	if cycle := findContextCycle(contextImports); len(cycle) > 0 {
		t.Errorf("cycle between business modules: %s", strings.Join(cycle, " -> "))
	}
}

func recordContextImport(edges map[string]map[string]bool, source, target string) {
	src := strings.Split(source, "/")
	dst := strings.Split(target, "/")
	if src[0] != "modules" || dst[0] != "modules" || len(src) < 2 || len(dst) < 2 || src[1] == dst[1] {
		return
	}
	if edges[src[1]] == nil {
		edges[src[1]] = make(map[string]bool)
	}
	edges[src[1]][dst[1]] = true
}

func findContextCycle(edges map[string]map[string]bool) []string {
	visited := make(map[string]bool)
	active := make(map[string]int)
	var stack []string
	var visit func(string) []string
	visit = func(module string) []string {
		if start, ok := active[module]; ok {
			return append(stack[start:], module)
		}
		if visited[module] {
			return nil
		}
		active[module] = len(stack)
		stack = append(stack, module)
		for dependency := range edges[module] {
			if cycle := visit(dependency); cycle != nil {
				return cycle
			}
		}
		stack = stack[:len(stack)-1]
		delete(active, module)
		visited[module] = true
		return nil
	}
	for module := range edges {
		if cycle := visit(module); cycle != nil {
			return cycle
		}
	}
	return nil
}

func allowsDependency(source, target string) bool {
	if role, ok := strings.CutPrefix(source, "cmd/"); ok {
		return target == "bootstrap/"+role
	}
	src := strings.Split(source, "/")
	dst := strings.Split(target, "/")
	if src[0] == "bootstrap" {
		return dst[0] == "bootstrap" || dst[0] == "modules" || dst[0] == "platform"
	}
	if src[0] != "modules" {
		return src[0] == "platform" && dst[0] == "platform"
	}
	if len(src) < 2 || (dst[0] == "modules" && len(dst) < 3) {
		return false
	}
	sameModule := dst[0] == "modules" && dst[1] == src[1]
	if len(src) == 2 {
		return sameModule || dst[0] == "platform"
	}
	switch src[2] {
	case "domain":
		return sameModule && dst[2] == "domain"
	case "application":
		if len(src) >= 4 && src[3] == "contract" {
			return false
		}
		if len(dst) == 4 && dst[0] == "modules" && dst[2] == "application" && dst[3] == "contract" {
			return true
		}
		return sameModule && (dst[2] == "domain" || dst[2] == "application")
	case "delivery", "infrastructure":
		if dst[0] == "platform" {
			return true
		}
		return sameModule && (dst[2] == "application" || dst[2] == "domain" || dst[2] == src[2])
	default:
		return false
	}
}

func allowsExternalDependency(source, importPath string) bool {
	src := strings.Split(source, "/")
	if len(src) < 3 || src[0] != "modules" || (src[2] != "domain" && src[2] != "application") {
		return true
	}
	if strings.HasPrefix(importPath, "MindGraph/") {
		return false
	}
	repository, _, _ := strings.Cut(importPath, "/")
	switch repository {
	case "database", "log", "os":
		return false
	}
	if importPath == "net/http" || strings.HasPrefix(importPath, "net/http/") {
		return false
	}
	return !strings.Contains(repository, ".") || importPath == "github.com/google/uuid" ||
		(src[1] == "accounts" && src[2] == "domain" && importPath == "golang.org/x/text/language")
}
