extends Label

var kill_count: int = 0
var _watched_npcs: Array[Node] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_update_label()

	var scene_tree := get_tree()
	scene_tree.node_added.connect(_on_node_added)

	var scene_root: Node = self
	while scene_root.get_parent() != null and scene_root.get_parent() != scene_tree.root:
		scene_root = scene_root.get_parent()
	_watch_existing_nodes(scene_root)


func _on_node_added(node: Node) -> void:
	_watch_npc(node)


func _watch_existing_nodes(node: Node) -> void:
	_watch_npc(node)
	for child in node.get_children():
		_watch_existing_nodes(child)


func _watch_npc(node: Node) -> void:
	if not node.has_method("set_ai_tier") or _watched_npcs.has(node):
		return

	_watched_npcs.append(node)
	node.tree_exiting.connect(_on_npc_tree_exiting.bind(node))


func _on_npc_tree_exiting(npc: Node) -> void:
	if not npc.is_queued_for_deletion():
		return

	kill_count += 1
	_update_label()


func _update_label() -> void:
	text = "Kill count: %d" % kill_count
