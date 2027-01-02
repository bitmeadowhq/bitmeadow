package modules

import . "github.com/bitmeadowhq/bitmeadow/collider/internal/framework"

// The host adapter is where NitroUI reaches BitmeadowUI: only it knows how
// a script got to a view.
var nitroUIModules = []Module{
	// NitroUI's layout contract and the unit Static Hermes compiled to call
	// it, both the fork's files, which a generator commits. The unit calls
	// the provider the host adapter defines in Swift, inside one image, so
	// it links into the adapter's unit.
	{
		Name: "NitroLayoutUnit", Domain: "nitro-ui", Kind: CLibrary, Hermes: true, Unit: "NitroUIHost",
		Path:         "frameworks/nitro-ui/Sources/NitroLayoutUnit",
		HeaderSearch: []string{"Generated"},
		// A unit names the Hermes it was compiled for, with assertions or
		// without, and Collider's Hermes is built without.
		Defines: []Setting{All("NDEBUG")},
		Targets: []Platform{MacOS, Linux},
	},
	{
		Name: "NitroUIHost", Domain: "nitro-ui", Kind: Library, Cxx: true,
		Path:    "frameworks/nitro-ui/Sources/NitroUIHost",
		Imports: Imports("BitmeadowUI", "BitmeadowGeometry", "BitmeadowDiagnostics", "BitmeadowSynchronization", "JavaScriptExecution", "NitroLayoutUnit"),
		Targets: []Platform{MacOS, Linux},
	},
	{
		Name: "NitroUIHostTests", Domain: "validation", Kind: TestSuite, Cxx: true, SuppliesEntry: true,
		Path:      "frameworks/nitro-ui/Tests/NitroUIHostTests",
		Imports:   append(Imports("NitroUIHost", "BitmeadowUI", "BitmeadowGeometry", "JavaScriptExecution", "UITestSupport"), Only("LinuxReactor", Linux)),
		Platforms: []Platform{MacOS, Linux},
	},
}
