class_name InteractionTarget
extends RefCounted
## Helpers for finding the node that handles interaction for a physics collider.
## Any node with `interact(player)` and `get_prompt(player) -> String` counts as
## interactable. The collider itself or one of its ancestors can implement it.


static func resolve(collider: Object) -> Node:
	var node := collider as Node
	while node != null:
		if node.has_method("interact") and node.has_method("get_prompt"):
			return node
		node = node.get_parent()
	return null
