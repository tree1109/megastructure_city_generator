shader_type spatial;
render_mode cull_disabled;
// Trees of the bays around the walker, whose close mesh fades in over the fine one.
#define TREE_SWAP
#include "res://shaders/world/tree.gdshaderinc"
