package nitro

import (
	"bytes"
	"context"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/bitmeadowhq/bitmeadow/collider/internal/archive"
	"github.com/bitmeadowhq/bitmeadow/collider/internal/framework"
	"github.com/bitmeadowhq/bitmeadow/collider/internal/identity"
	"github.com/bitmeadowhq/bitmeadow/collider/internal/process"
	"github.com/bitmeadowhq/bitmeadow/collider/internal/role"
	"github.com/bitmeadowhq/bitmeadow/collider/internal/task"
)

// Specs is one package of NitroUI's fork whose specs name Bitmeadow's
// implementations. Nitrogen writes the C++ that binds an implementation to
// JavaScript, and that C++ compiles beside the implementation it names:
// the checkout commits what binds Bitmeadow's classes, and the fork's tree
// supplies what binds its own.
type Specs struct {
	// Name is the generator's name.
	Name string
	// Package is the package's directory below the fork's root, and Module
	// the module name its nitro.json declares.
	Package, Module string
	// Fork names the specs the fork implements itself, on every platform.
	Fork []string
	// Root is the committed directory, relative to the checkout.
	Root string
}

// Core is NitroUI's core package: timers, animation frames, logging, time,
// the platform and URLs. The URL classes are its own.
var Core = Specs{
	Name: "nitro-ui-core", Package: "packages/nitro-ui-core", Module: "NitroUICore",
	Fork: []string{"NativeURL", "NativeURLSearchParams"},
	Root: "frameworks/javascript/Sources/NitroUICore/Generated",
}

// Producer names the task that generates the specs' interface.
func (specs Specs) Producer() string { return specs.Name + ".generate" }

// nitrogenPackages are what Nitrogen reads from the registry, beside the
// compiler that builds nitro-core's JavaScript. Nitro's lockfile pins them
// and what they require.
var nitrogenPackages = []string{"typescript", "chalk", "ts-morph", "yargs", "zod"}

// generated is where Nitrogen writes, below a package, and platform the
// directory of Bitmeadow's output there. The fork commits all of it.
const (
	generated = "nitrogen/generated"
	platform  = "bitmeadow"
)

// Generate runs Nitro's Nitrogen over the package's specs in NitroUI's
// fork. Its tree holds, under the root, the C++ of the Bitmeadow platform's
// output that binds Bitmeadow's implementations. The fork commits every
// output, and the run fails when one differs from what this Nitrogen
// generates, because the C++ the fork's tree supplies and the checkout's
// must come from one generator.
func Generate(specs Specs) task.Task {
	nitro, ui := framework.PackageTask("nitro"), framework.PackageTask("nitro-ui")
	name := specs.Producer()
	return Linux.Environment.Reads(task.Task{
		Name: name, Role: role.Linux, Recipe: recipe, Outputs: []string{"tree"}, Needs: []string{nitro, ui},
		Inputs: func(ctx context.Context, env *task.Env) (identity.Inputs, error) {
			consumed := map[string]string{}
			for _, source := range []string{nitro, ui} {
				digest, err := env.Digest(source, "tree")
				if err != nil {
					return identity.Inputs{}, err
				}
				consumed[source] = digest
			}
			return identity.Inputs{
				Arguments: slices.Concat([]string{specs.Package, specs.Module, specs.Root}, nitrogenPackages, []string{"fork"}, specs.Fork),
				Tools:     map[string]string{"bun": Linux.bun.SHA256},
				Consumed:  consumed,
			}, nil
		},
		Run: func(ctx context.Context, env *task.Env, directory string) (map[string]string, error) {
			trees := map[string]string{nitro: filepath.Join(directory, "nitro"), ui: filepath.Join(directory, "nitro-ui")}
			for source, tree := range trees {
				archived, err := env.Fetch(ctx, source, "tree")
				if err != nil {
					return nil, err
				}
				if err := archive.Extract(archived, tree); err != nil {
					return nil, err
				}
			}
			fork, specified := trees[nitro], filepath.Join(trees[ui], filepath.FromSlash(specs.Package))
			const core = "packages/nitro-core"
			if err := install(ctx, fork, nitrogenPackages, map[string]string{"nitro-core": core}); err != nil {
				return nil, err
			}
			// The specs import the decorators from the Nitro this Nitrogen is.
			modules := filepath.Join(specified, "node_modules")
			if err := os.MkdirAll(modules, 0755); err != nil {
				return nil, err
			}
			if err := os.Symlink(filepath.Join(fork, filepath.FromSlash(core)), filepath.Join(modules, "nitro-core")); err != nil {
				return nil, err
			}
			program := filepath.Join(directory, "bin", "bun")
			if err := Linux.bun.Install(ctx, program); err != nil {
				return nil, err
			}
			root, variables, err := open(ctx, env, Linux, directory)
			if err != nil {
				return nil, err
			}
			variables = append(variables, "BUN_RUNTIME_TRANSPILER_CACHE_PATH=0", "DO_NOT_TRACK=1")
			output := filepath.Join(specified, filepath.FromSlash(generated))
			committed, err := snapshot(output)
			if err != nil {
				return nil, err
			}
			actions := []task.Action{
				{Name: name + ".core", Class: task.Generate, Command: process.Command{
					Path: program, Args: []string{"js/build.mjs"}, Dir: filepath.Join(fork, filepath.FromSlash(core)),
					Env: variables, Isolated: true, Root: root,
				}},
				{Name: name + ".nitrogen", Class: task.Generate, After: []string{name + ".core"}, Command: process.Command{
					Path: program, Args: []string{filepath.Join(fork, "packages", "nitrogen", "src", "index.ts")}, Dir: specified,
					Env: variables, Isolated: true, Root: root,
				}},
			}
			if err := env.Execute(ctx, actions); err != nil {
				return nil, err
			}
			written, err := snapshot(output)
			if err != nil {
				return nil, err
			}
			tree := filepath.Join(directory, "tree")
			var stale []string
			for _, path := range slices.Sorted(keys(committed, written)) {
				if !bytes.Equal(committed[path], written[path]) {
					stale = append(stale, path)
				}
				ours, inPlatform := strings.CutPrefix(path, platform+"/")
				if !inPlatform || !specs.binds(ours) {
					continue
				}
				destination := filepath.Join(tree, filepath.FromSlash(specs.Root), filepath.FromSlash(ours))
				if err := os.MkdirAll(filepath.Dir(destination), 0755); err != nil {
					return nil, err
				}
				if err := os.WriteFile(destination, written[path], 0644); err != nil {
					return nil, err
				}
			}
			if len(stale) > 0 {
				return nil, fmt.Errorf("NitroUI's fork commits output that differs from what Nitro's Nitrogen generates from %s:\n  %s\nregenerate it in the fork",
					specs.Package, strings.Join(stale, "\n  "))
			}
			archived := filepath.Join(directory, "tree.tar")
			return map[string]string{"tree": archived}, archive.Write(tree, archived)
		},
	})
}

// binds reports whether a file of the platform's output is C++ that binds
// Bitmeadow's C++ implementations. What Swift implementations read, and
// the module map for them, stay out of a module that holds no Swift. What
// binds an implementation of the fork's own compiles there, beside it.
func (specs Specs) binds(path string) bool {
	name := filepath.Base(path)
	if strings.Contains(path, "Swift") || name == "module.modulemap" {
		return false
	}
	for _, implemented := range specs.Fork {
		if name == "Hybrid"+implemented+"SpecClass.cpp" {
			return false
		}
	}
	return strings.HasPrefix(path, "c++/") || !strings.Contains(path, "/")
}

// snapshot reads every file below a directory, by slash-separated path.
func snapshot(directory string) (map[string][]byte, error) {
	files := map[string][]byte{}
	err := filepath.WalkDir(directory, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() {
			return err
		}
		relative, err := filepath.Rel(directory, path)
		if err != nil {
			return err
		}
		files[filepath.ToSlash(relative)], err = os.ReadFile(path)
		return err
	})
	return files, err
}

// keys are the paths either snapshot holds.
func keys(snapshots ...map[string][]byte) func(func(string) bool) {
	return func(yield func(string) bool) {
		seen := map[string]bool{}
		for _, files := range snapshots {
			for path := range files {
				if !seen[path] {
					seen[path] = true
					if !yield(path) {
						return
					}
				}
			}
		}
	}
}
