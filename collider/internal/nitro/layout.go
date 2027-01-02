package nitro

import (
	"context"
	"os"
	"path/filepath"
	"slices"

	"github.com/bitmeadowhq/bitmeadow/collider/internal/archive"
	"github.com/bitmeadowhq/bitmeadow/collider/internal/framework"
	"github.com/bitmeadowhq/bitmeadow/collider/internal/identity"
	"github.com/bitmeadowhq/bitmeadow/collider/internal/role"
	"github.com/bitmeadowhq/bitmeadow/collider/internal/task"
)

// Contract is source of NitroUI's fork that binds whichever implementation
// it links with, so it compiles beside Bitmeadow's: the checkout commits a
// copy, and the copy is the fork's file at the pin.
type Contract struct {
	// Name is the generator's name.
	Name string
	// Files are the fork's files by the checkout path each is committed at.
	Files map[string]string
	// Roots are the committed directories, which hold nothing else.
	Roots []string
}

// Layout is NitroUI's layout interface: the C functions a provider
// implements, and the unit Static Hermes compiled to call them from
// JavaScript, which is the same for every provider.
var Layout = Contract{
	Name: "nitro-ui-layout",
	Files: map[string]string{
		layoutUnit + "include/NitroLayout/Layout.h":            layoutPackage + "include/NitroLayout/Layout.h",
		layoutUnit + "Generated/nitroLayout.c":                 layoutPackage + "Generated/nitroLayout.c",
		layoutUnit + "Generated/ffigen_nitroLayout_adapters.h": layoutPackage + "Generated/ffigen_nitroLayout_adapters.h",
	},
	Roots: []string{layoutUnit + "include/NitroLayout", layoutUnit + "Generated"},
}

const (
	layoutUnit    = "frameworks/nitro-ui/Sources/NitroLayoutUnit/"
	layoutPackage = "packages/nitro-ui-layout/"
)

// Producer names the task that copies the contract.
func (contract Contract) Producer() string { return contract.Name + ".generate" }

// Copy takes a contract's files from the fork's tree.
func Copy(contract Contract) task.Task {
	ui := framework.PackageTask("nitro-ui")
	destinations := slices.Sorted(func(yield func(string) bool) {
		for destination := range contract.Files {
			if !yield(destination) {
				return
			}
		}
	})
	return task.Task{
		Name: contract.Producer(), Role: role.Linux, Recipe: recipe, Outputs: []string{"tree"}, Needs: []string{ui},
		Inputs: func(ctx context.Context, env *task.Env) (identity.Inputs, error) {
			digest, err := env.Digest(ui, "tree")
			if err != nil {
				return identity.Inputs{}, err
			}
			arguments := []string{"copy"}
			for _, destination := range destinations {
				arguments = append(arguments, destination, contract.Files[destination])
			}
			return identity.Inputs{Arguments: arguments, Consumed: map[string]string{ui: digest}}, nil
		},
		Run: func(ctx context.Context, env *task.Env, directory string) (map[string]string, error) {
			archived, err := env.Fetch(ctx, ui, "tree")
			if err != nil {
				return nil, err
			}
			fork, tree := filepath.Join(directory, "nitro-ui"), filepath.Join(directory, "tree")
			if err := archive.Extract(archived, fork); err != nil {
				return nil, err
			}
			for _, destination := range destinations {
				data, err := os.ReadFile(filepath.Join(fork, filepath.FromSlash(contract.Files[destination])))
				if err != nil {
					return nil, err
				}
				path := filepath.Join(tree, filepath.FromSlash(destination))
				if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
					return nil, err
				}
				if err := os.WriteFile(path, data, 0644); err != nil {
					return nil, err
				}
			}
			copied := filepath.Join(directory, "tree.tar")
			return map[string]string{"tree": copied}, archive.Write(tree, copied)
		},
	}
}
