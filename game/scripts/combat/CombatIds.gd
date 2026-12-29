extends RefCounted
class_name CombatIds
## 战斗、联机和舞台共用的字符串 ID。顺序与 GameState.CHAR_ORDER 和技能栏一致。

const CHAR_WHALE := "whale"
const CHAR_CLAUDE := "claude"
const CHAR_CHATGPT := "chatgpt"
const CHAR_GEMINI := "gemini"
const ALL_CHARS := [CHAR_WHALE, CHAR_CLAUDE, CHAR_CHATGPT, CHAR_GEMINI]

const SLOT_Q := "Q"
const SLOT_E := "E"
const SLOT_R := "R"
const SLOT_F := "F"
const BASIC_SLOTS := [SLOT_Q, SLOT_E, SLOT_R]
const ALL_SLOTS := [SLOT_Q, SLOT_E, SLOT_R, SLOT_F]

const STAGE_STAR_TEMPLE := "star_temple"
const STAGE_SKY_ISLANDS := "sky_islands"
const STAGE_CYBER_TOWER := "cyber_tower"
const STAGE_FROST_CITADEL := "frost_citadel"
const STAGE_BAMBOO_VALLEY := "bamboo_valley"

# 掩码使用位值，与碰撞层序号分开。
const LAYER_WORLD := 1
const LAYER_FIGHTER := 2
const LAYER_WORLD_AND_FIGHTER := 3
