extends RefCounted
## 五个舞台共用的天空和边界着色器。地板着色器与碰撞尺寸一起保留在 ArenaBuilder。

const SKY_SHADER: Shader = preload("res://shaders/arena_sky.gdshader")
const BARRIER_SHADER: Shader = preload("res://shaders/arena_barrier.gdshader")

# 兼容既有调用方（ArenaLightingRig.gd / ArenaLayoutBuilder.gd 仍执行 .code = ArenaShaders.SKY/BARRIER）。
# 待调用方改为直接绑定 SKY_SHADER / BARRIER_SHADER 后，可移除下列兼容静态属性。
static var SKY: String:
	get:
		return SKY_SHADER.code

static var BARRIER: String:
	get:
		return BARRIER_SHADER.code
