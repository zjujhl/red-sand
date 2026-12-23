class_name Cmd
## 一个物理帧的操作输入。玩家和机器人都只产生 Cmd，日后联机时可直接同步它。
var move := Vector2.ZERO   # x 右 y 前
var yaw := 0.0
var pitch := 0.0
var jump := false
var crouch := false
var walk := false
var fire := false
var fire2 := false
var reload := false
var use := false
