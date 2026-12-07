extends SceneTree
## Isolated leak repro (Godot 4.x). From PolyDock app/debug/qa2/stage_orphan.gd (QA2-05).
## When a soak shows orphan nodes growing per cycle, Node.print_orphan_nodes() names the type;
## then build the suspect N times in isolation and compare counts. A minimal repro turns a vague
## "small leak" into a one-line fix owners accept.
##   godot --headless --path <proj> -s res://debug/qa2/orphan_repro.gd
## PolyDock result: 10x Stage.new(null) → 10 orphan TextureRect + "10 RIDs of type CanvasItem were
## leaked" (a member initializer `var _bg := TextureRect.new()` only add_child()ed when a background
## texture existed).

const SUSPECT := "res://game/ui/stage.gd"
const N := 10


func _initialize() -> void:
	var Suspect: Variant = load(SUSPECT)
	var before := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for i in N:
		var s: Node = Suspect.new()        # construct exactly as the game does (args included)
		root.add_child(s)
		s.queue_free()
	await process_frame
	await process_frame                    # queue_free completes at end of frame
	var after := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	print("ORPHAN_REPRO %s x%d: orphans before=%d after=%d" % [SUSPECT, N, before, after])
	if after > before:
		Node.print_orphan_nodes()
	quit()
