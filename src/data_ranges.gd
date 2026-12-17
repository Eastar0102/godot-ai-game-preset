extends RefCounted
## Allowed ranges for numeric data fields: [min, max, step].
## Used by the debug overlay (slider limits) and by tests (validation).
## When you add a tunable field to data/*.json, add its range here too.

const RANGES := {
	"music": {
		"fade_seconds": [0.0, 5.0, 0.1],
		"duck_db": [-30.0, 0.0, 1.0],
		"pause_duck_db": [-30.0, 0.0, 1.0],
	},
}
