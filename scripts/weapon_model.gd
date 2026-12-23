class_name WeaponModel
extends Node3D
## 由零件表拼出的武器模型。枪口朝 -Z，原点在握把。零件表同时用于生成 HUD 剪影。

const PAL := {
	"steel": [Color(0.235, 0.24, 0.26), 0.40, 0.45],
	"dark": [Color(0.115, 0.12, 0.13), 0.5, 0.2],
	"poly": [Color(0.165, 0.17, 0.175), 0.62, 0.0],
	"wood": [Color(0.40, 0.205, 0.10), 0.48, 0.0],
	"wood2": [Color(0.33, 0.15, 0.06), 0.5, 0.0],
	"tan": [Color(0.47, 0.40, 0.28), 0.7, 0.0],
	"green": [Color(0.22, 0.27, 0.17), 0.7, 0.0],
	"silver": [Color(0.60, 0.61, 0.63), 0.30, 0.55],
	"brass": [Color(0.75, 0.55, 0.22), 0.35, 0.8],
	"red": [Color(0.75, 0.10, 0.07), 0.5, 0.0],
	"white": [Color(0.78, 0.79, 0.80), 0.5, 0.0],
	"lens": [Color(0.10, 0.20, 0.36), 0.08, 0.6],
	"led": [Color(1.0, 0.12, 0.08), 0.4, 0.0],
	"blue": [Color(0.16, 0.30, 0.48), 0.55, 0.1],
	"screen": [Color(0.35, 0.75, 0.30), 0.4, 0.0],
}

# [形状 b盒/c沿Z圆柱/v沿Y圆柱, 位置, 尺寸(c: 半径前,半径后,长), 材质, x旋转度]
const GUNS := {
	"k47": {muzzle = Vector3(0, 0.078, -0.70), fore = Vector3(-0.005, 0.045, -0.33), len = 0.95, parts = [
		["b", Vector3(0, 0.058, -0.075), Vector3(0.042, 0.062, 0.29), "steel", 0],
		["c", Vector3(0, 0.092, -0.065), Vector3(0.0205, 0.0205, 0.25), "steel", 0],
		["b", Vector3(0.0225, 0.088, -0.07), Vector3(0.006, 0.012, 0.10), "dark", 0],
		["b", Vector3(0.032, 0.088, -0.115), Vector3(0.022, 0.009, 0.012), "silver", 0],
		["b", Vector3(0.0225, 0.045, -0.03), Vector3(0.004, 0.012, 0.085), "dark", 4],
		["b", Vector3(0, 0.06, -0.31), Vector3(0.050, 0.050, 0.185), "wood", 0],
		["b", Vector3(0, 0.06, -0.225), Vector3(0.052, 0.058, 0.016), "steel", 0],
		["b", Vector3(0, 0.06, -0.405), Vector3(0.048, 0.054, 0.014), "steel", 0],
		["c", Vector3(0, 0.103, -0.305), Vector3(0.017, 0.019, 0.16), "wood2", 0],
		["c", Vector3(0, 0.103, -0.42), Vector3(0.0125, 0.0125, 0.075), "steel", 0],
		["b", Vector3(0, 0.092, -0.462), Vector3(0.022, 0.042, 0.022), "steel", 14],
		["c", Vector3(0, 0.078, -0.50), Vector3(0.0095, 0.0105, 0.30), "steel", 0],
		["c", Vector3(0, 0.055, -0.50), Vector3(0.004, 0.004, 0.18), "silver", 0],
		["c", Vector3(0, 0.078, -0.67), Vector3(0.0145, 0.0135, 0.055), "dark", 0],
		["b", Vector3(0, 0.106, -0.605), Vector3(0.016, 0.052, 0.022), "steel", 0],
		["b", Vector3(0, 0.140, -0.605), Vector3(0.004, 0.022, 0.005), "dark", 0],
		["b", Vector3(0, 0.121, -0.205), Vector3(0.022, 0.018, 0.050), "steel", 6],
		["b", Vector3(0, 0.040, 0.115), Vector3(0.036, 0.052, 0.09), "wood", -4],
		["b", Vector3(0, 0.020, 0.215), Vector3(0.036, 0.078, 0.15), "wood", -7],
		["b", Vector3(0, 0.010, 0.297), Vector3(0.038, 0.105, 0.018), "steel", -4],
		["b", Vector3(0, -0.032, 0.022), Vector3(0.032, 0.098, 0.043), "wood2", 18],
		["b", Vector3(0, 0.006, -0.045), Vector3(0.010, 0.006, 0.075), "steel", 0],
		["b", Vector3(0, 0.014, -0.042), Vector3(0.006, 0.026, 0.008), "dark", -12],
	], mag = [
		["b", Vector3(0, -0.005, -0.125), Vector3(0.027, 0.075, 0.060), "steel", -8],
		["b", Vector3(0, -0.070, -0.142), Vector3(0.0265, 0.075, 0.060), "steel", -20],
		["b", Vector3(0, -0.130, -0.172), Vector3(0.026, 0.070, 0.060), "steel", -32],
		["b", Vector3(0, -0.162, -0.194), Vector3(0.030, 0.010, 0.064), "dark", -32],
	]},
	"r4": {muzzle = Vector3(0, 0.075, -0.72), fore = Vector3(-0.005, 0.040, -0.31), len = 0.93, parts = [
		["b", Vector3(0, 0.078, -0.085), Vector3(0.040, 0.046, 0.27), "poly", 0],
		["b", Vector3(0, 0.040, -0.065), Vector3(0.036, 0.044, 0.19), "dark", 0],
		["b", Vector3(0, 0.018, -0.135), Vector3(0.034, 0.052, 0.074), "dark", 0],
		["b", Vector3(0.021, 0.078, -0.085), Vector3(0.004, 0.018, 0.07), "steel", 0],
		["b", Vector3(0, 0.106, -0.17), Vector3(0.020, 0.012, 0.42), "dark", 0],
		["b", Vector3(0, 0.074, -0.325), Vector3(0.048, 0.056, 0.235), "poly", 0],
		["b", Vector3(0.0255, 0.074, -0.325), Vector3(0.006, 0.020, 0.21), "dark", 0],
		["b", Vector3(-0.0255, 0.074, -0.325), Vector3(0.006, 0.020, 0.21), "dark", 0],
		["b", Vector3(0, 0.043, -0.325), Vector3(0.020, 0.008, 0.21), "dark", 0],
		["c", Vector3(0, 0.075, -0.49), Vector3(0.009, 0.0105, 0.12), "steel", 0],
		["c", Vector3(0, 0.075, -0.63), Vector3(0.019, 0.019, 0.19), "poly", 0],
		["c", Vector3(0, 0.075, -0.545), Vector3(0.0205, 0.0205, 0.018), "dark", 0],
		["b", Vector3(0, 0.127, -0.075), Vector3(0.030, 0.008, 0.075), "dark", 0],
		["c", Vector3(0, 0.150, -0.075), Vector3(0.021, 0.021, 0.082), "poly", 0],
		["c", Vector3(0, 0.150, -0.1175), Vector3(0.0165, 0.0165, 0.004), "lens", 0],
		["c", Vector3(0, 0.150, -0.0325), Vector3(0.0165, 0.0165, 0.004), "lens", 0],
		["v", Vector3(0.026, 0.150, -0.075), Vector3(0.007, 0.007, 0.016), "dark", 0],
		["b", Vector3(0, 0.122, -0.40), Vector3(0.010, 0.030, 0.014), "dark", 0],
		["c", Vector3(0, 0.070, 0.115), Vector3(0.015, 0.015, 0.15), "dark", 0],
		["b", Vector3(0, 0.058, 0.185), Vector3(0.036, 0.062, 0.115), "poly", 0],
		["b", Vector3(0, 0.028, 0.205), Vector3(0.028, 0.060, 0.075), "poly", 18],
		["b", Vector3(0, 0.040, 0.247), Vector3(0.036, 0.112, 0.016), "dark", 0],
		["b", Vector3(0, -0.032, 0.020), Vector3(0.030, 0.092, 0.042), "poly", 20],
		["b", Vector3(0, 0.002, -0.050), Vector3(0.010, 0.006, 0.065), "dark", 0],
		["b", Vector3(0, 0.012, -0.045), Vector3(0.006, 0.026, 0.008), "steel", -12],
	], mag = [
		["b", Vector3(0, -0.035, -0.137), Vector3(0.024, 0.085, 0.060), "tan", -5],
		["b", Vector3(0, -0.100, -0.147), Vector3(0.024, 0.065, 0.060), "tan", -13],
		["b", Vector3(0, -0.132, -0.155), Vector3(0.029, 0.012, 0.066), "dark", -13],
	]},
	"v10": {muzzle = Vector3(0, 0.062, -0.42), fore = Vector3(-0.005, 0.008, -0.235), len = 0.62, parts = [
		["b", Vector3(0, 0.062, -0.09), Vector3(0.044, 0.062, 0.30), "poly", 0],
		["b", Vector3(0, 0.099, -0.10), Vector3(0.022, 0.012, 0.27), "dark", 0],
		["b", Vector3(0, 0.030, -0.215), Vector3(0.036, 0.020, 0.09), "dark", 0],
		["b", Vector3(0, -0.010, -0.235), Vector3(0.026, 0.075, 0.030), "poly", 8],
		["c", Vector3(0, 0.062, -0.29), Vector3(0.019, 0.022, 0.10), "dark", 0],
		["c", Vector3(0, 0.062, -0.375), Vector3(0.0125, 0.0125, 0.09), "steel", 0],
		["b", Vector3(0.023, 0.072, -0.12), Vector3(0.004, 0.018, 0.10), "steel", 0],
		["b", Vector3(0, 0.116, -0.215), Vector3(0.008, 0.024, 0.012), "dark", 0],
		["b", Vector3(0, 0.116, 0.015), Vector3(0.020, 0.022, 0.012), "dark", 0],
		["b", Vector3(0.016, 0.075, 0.13), Vector3(0.007, 0.012, 0.17), "steel", 0],
		["b", Vector3(-0.016, 0.075, 0.13), Vector3(0.007, 0.012, 0.17), "steel", 0],
		["b", Vector3(0, 0.045, 0.212), Vector3(0.042, 0.092, 0.014), "poly", 0],
		["b", Vector3(0, -0.012, -0.005), Vector3(0.032, 0.125, 0.052), "poly", 10],
		["b", Vector3(0, 0.004, -0.075), Vector3(0.010, 0.006, 0.075), "dark", 0],
		["b", Vector3(0, 0.016, -0.060), Vector3(0.006, 0.024, 0.008), "steel", -12],
	], mag = [
		["b", Vector3(0, -0.115, 0.018), Vector3(0.022, 0.130, 0.036), "steel", 10],
		["b", Vector3(0, -0.182, 0.030), Vector3(0.028, 0.012, 0.042), "dark", 10],
	]},
	"n96": {muzzle = Vector3(0, 0.082, -0.86), fore = Vector3(-0.005, 0.030, -0.30), len = 1.18, parts = [
		["b", Vector3(0, 0.040, -0.11), Vector3(0.048, 0.056, 0.46), "green", 0],
		["b", Vector3(0, 0.030, -0.36), Vector3(0.042, 0.040, 0.10), "green", -7],
		["c", Vector3(0, 0.082, -0.06), Vector3(0.0215, 0.0215, 0.30), "steel", 0],
		["b", Vector3(0.020, 0.084, -0.045), Vector3(0.006, 0.014, 0.085), "dark", 0],
		["c", Vector3(0, 0.082, -0.50), Vector3(0.0125, 0.0165, 0.60), "steel", 0],
		["b", Vector3(0, 0.082, -0.825), Vector3(0.036, 0.026, 0.070), "dark", 0],
		["b", Vector3(0, 0.082, -0.825), Vector3(0.038, 0.012, 0.018), "steel", 0],
		["b", Vector3(0, 0.112, -0.055), Vector3(0.022, 0.014, 0.22), "dark", 0],
		["b", Vector3(0, 0.126, -0.115), Vector3(0.026, 0.026, 0.022), "dark", 0],
		["b", Vector3(0, 0.126, 0.005), Vector3(0.026, 0.026, 0.022), "dark", 0],
		["c", Vector3(0, 0.152, -0.055), Vector3(0.0155, 0.0155, 0.22), "poly", 0],
		["c", Vector3(0, 0.152, -0.205), Vector3(0.029, 0.0165, 0.09), "poly", 0],
		["c", Vector3(0, 0.152, -0.262), Vector3(0.029, 0.029, 0.03), "poly", 0],
		["c", Vector3(0, 0.152, -0.2785), Vector3(0.025, 0.025, 0.004), "lens", 0],
		["c", Vector3(0, 0.152, 0.082), Vector3(0.0165, 0.023, 0.065), "poly", 0],
		["v", Vector3(0, 0.176, -0.055), Vector3(0.010, 0.011, 0.022), "dark", 0],
		["v", Vector3(0.022, 0.152, -0.055), Vector3(0.010, 0.010, 0.020), "dark", 0],
		["b", Vector3(0.036, 0.076, 0.045), Vector3(0.045, 0.010, 0.010), "silver", 0],
		["b", Vector3(0.060, 0.070, 0.045), Vector3(0.018, 0.018, 0.018), "dark", 0],
		["b", Vector3(0, 0.038, 0.175), Vector3(0.042, 0.062, 0.14), "green", 0],
		["b", Vector3(0, 0.012, 0.275), Vector3(0.042, 0.112, 0.12), "green", 0],
		["b", Vector3(0, 0.078, 0.245), Vector3(0.034, 0.026, 0.13), "dark", 0],
		["b", Vector3(0, 0.014, 0.344), Vector3(0.040, 0.122, 0.022), "dark", 0],
		["b", Vector3(0, -0.026, 0.030), Vector3(0.034, 0.100, 0.046), "green", 16],
		["b", Vector3(0, 0.002, -0.040), Vector3(0.010, 0.006, 0.070), "dark", 0],
		["b", Vector3(0, 0.012, -0.036), Vector3(0.006, 0.024, 0.008), "steel", -12],
		["b", Vector3(0.017, 0.010, -0.42), Vector3(0.010, 0.012, 0.19), "dark", 3],
		["b", Vector3(-0.017, 0.010, -0.42), Vector3(0.010, 0.012, 0.19), "dark", 3],
	], mag = [
		["b", Vector3(0, -0.012, -0.125), Vector3(0.030, 0.070, 0.085), "steel", 0],
		["b", Vector3(0, -0.048, -0.125), Vector3(0.034, 0.008, 0.089), "dark", 0],
	]},
	"g9": {muzzle = Vector3(0, 0.052, -0.165), fore = Vector3(-0.012, -0.030, -0.005), len = 0.21, pistol = true, parts = [
		["b", Vector3(0, 0.020, -0.075), Vector3(0.026, 0.020, 0.150), "poly", 0],
		["b", Vector3(0, -0.030, 0.012), Vector3(0.029, 0.098, 0.048), "poly", 16],
		["b", Vector3(0, -0.005, -0.045), Vector3(0.009, 0.005, 0.055), "poly", 0],
		["b", Vector3(0, 0.004, -0.072), Vector3(0.009, 0.024, 0.005), "poly", 0],
		["b", Vector3(0, 0.006, -0.036), Vector3(0.005, 0.020, 0.007), "dark", -12],
		["c", Vector3(0, 0.050, -0.155), Vector3(0.0065, 0.0065, 0.018), "steel", 0],
	], slide = [
		["b", Vector3(0, 0.047, -0.062), Vector3(0.027, 0.033, 0.180), "steel", 0],
		["b", Vector3(0.0125, 0.052, -0.075), Vector3(0.004, 0.018, 0.034), "silver", 0],
		["b", Vector3(0, 0.066, -0.142), Vector3(0.004, 0.007, 0.006), "white", 0],
		["b", Vector3(0, 0.066, 0.016), Vector3(0.018, 0.008, 0.008), "dark", 0],
	], mag = [
		["b", Vector3(0, -0.080, 0.027), Vector3(0.031, 0.012, 0.052), "dark", 16],
	]},
	"u45": {muzzle = Vector3(0, 0.054, -0.32), fore = Vector3(-0.012, -0.030, -0.005), len = 0.36, pistol = true, parts = [
		["b", Vector3(0, 0.021, -0.080), Vector3(0.028, 0.022, 0.160), "poly", 0],
		["b", Vector3(0, -0.032, 0.013), Vector3(0.030, 0.104, 0.050), "poly", 14],
		["b", Vector3(0, -0.006, -0.048), Vector3(0.009, 0.005, 0.060), "poly", 0],
		["b", Vector3(0, 0.004, -0.077), Vector3(0.009, 0.026, 0.005), "poly", 0],
		["b", Vector3(0, 0.006, -0.038), Vector3(0.005, 0.020, 0.007), "steel", -12],
		["c", Vector3(0, 0.052, -0.245), Vector3(0.0165, 0.0165, 0.150), "dark", 0],
		["c", Vector3(0, 0.052, -0.180), Vector3(0.0175, 0.0175, 0.016), "steel", 0],
	], slide = [
		["b", Vector3(0, 0.050, -0.066), Vector3(0.029, 0.036, 0.190), "dark", 0],
		["b", Vector3(0.0135, 0.055, -0.078), Vector3(0.004, 0.018, 0.036), "steel", 0],
		["b", Vector3(0, 0.0715, -0.150), Vector3(0.004, 0.009, 0.006), "white", 0],
		["b", Vector3(0, 0.0715, 0.018), Vector3(0.018, 0.010, 0.008), "dark", 0],
	], mag = [
		["b", Vector3(0, -0.086, 0.027), Vector3(0.032, 0.012, 0.054), "dark", 14],
	]},
	"hawk": {muzzle = Vector3(0, 0.060, -0.235), fore = Vector3(-0.012, -0.030, -0.005), len = 0.28, pistol = true, parts = [
		["b", Vector3(0, 0.024, -0.105), Vector3(0.031, 0.026, 0.215), "silver", 0],
		["b", Vector3(0, -0.032, 0.014), Vector3(0.034, 0.108, 0.056), "dark", 13],
		["b", Vector3(0, -0.006, -0.052), Vector3(0.010, 0.006, 0.066), "silver", 0],
		["b", Vector3(0, 0.005, -0.084), Vector3(0.010, 0.026, 0.006), "silver", 0],
		["b", Vector3(0, 0.007, -0.040), Vector3(0.006, 0.022, 0.008), "brass", -12],
		["b", Vector3(0, 0.060, -0.170), Vector3(0.028, 0.040, 0.125), "silver", 0],
		["c", Vector3(0, 0.060, -0.232), Vector3(0.0085, 0.0085, 0.004), "dark", 0],
		["b", Vector3(0, 0.082, -0.160), Vector3(0.012, 0.007, 0.140), "silver", 0],
		["b", Vector3(0, 0.060, 0.042), Vector3(0.010, 0.022, 0.018), "dark", -20],
	], slide = [
		["b", Vector3(0, 0.060, -0.040), Vector3(0.033, 0.044, 0.140), "silver", 0],
		["b", Vector3(0, 0.0855, 0.020), Vector3(0.020, 0.010, 0.010), "dark", 0],
	], mag = [
		["b", Vector3(0, -0.090, 0.028), Vector3(0.036, 0.013, 0.060), "dark", 13],
	]},
	"knife": {muzzle = Vector3(0, 0.02, -0.2), fore = Vector3.ZERO, len = 0.3, pistol = true, parts = [
		["b", Vector3(0, 0, 0.02), Vector3(0.022, 0.030, 0.115), "dark", 0],
		["b", Vector3(0, 0, 0.0), Vector3(0.024, 0.033, 0.010), "steel", 0],
		["b", Vector3(0, 0, 0.035), Vector3(0.024, 0.033, 0.010), "steel", 0],
		["b", Vector3(0, 0.0, -0.042), Vector3(0.026, 0.058, 0.010), "steel", 0],
		["b", Vector3(0, 0.003, -0.110), Vector3(0.005, 0.030, 0.130), "silver", 0],
		["b", Vector3(0, 0.009, -0.188), Vector3(0.0045, 0.019, 0.045), "silver", -14],
	]},
	"he": {muzzle = Vector3.ZERO, fore = Vector3.ZERO, len = 0.14, pistol = true, nade = true, parts = [
		["v", Vector3(0, 0.0, 0), Vector3(0.026, 0.030, 0.030), "green", 0],
		["v", Vector3(0, -0.026, 0), Vector3(0.030, 0.020, 0.024), "green", 0],
		["v", Vector3(0, 0.022, 0), Vector3(0.016, 0.026, 0.014), "green", 0],
		["v", Vector3(0, 0.038, 0), Vector3(0.011, 0.012, 0.020), "steel", 0],
		["b", Vector3(0, 0.028, 0.022), Vector3(0.010, 0.055, 0.005), "silver", -14],
		["b", Vector3(0, 0.0, 0), Vector3(0.0605, 0.006, 0.030), "brass", 0],
	]},
	"flash": {muzzle = Vector3.ZERO, fore = Vector3.ZERO, len = 0.14, pistol = true, nade = true, parts = [
		["v", Vector3(0, -0.005, 0), Vector3(0.021, 0.021, 0.080), "blue", 0],
		["v", Vector3(0, 0.036, 0), Vector3(0.023, 0.023, 0.010), "steel", 0],
		["v", Vector3(0, -0.045, 0), Vector3(0.023, 0.023, 0.010), "steel", 0],
		["v", Vector3(0, 0.052, 0), Vector3(0.010, 0.012, 0.024), "steel", 0],
		["b", Vector3(0, 0.032, 0.024), Vector3(0.010, 0.060, 0.005), "silver", -6],
	]},
	"smoke": {muzzle = Vector3.ZERO, fore = Vector3.ZERO, len = 0.14, pistol = true, nade = true, parts = [
		["v", Vector3(0, -0.005, 0), Vector3(0.027, 0.027, 0.095), "poly", 0],
		["v", Vector3(0, 0.014, 0), Vector3(0.0278, 0.0278, 0.018), "white", 0],
		["v", Vector3(0, 0.048, 0), Vector3(0.024, 0.027, 0.012), "steel", 0],
		["v", Vector3(0, 0.062, 0), Vector3(0.010, 0.012, 0.022), "steel", 0],
		["b", Vector3(0, 0.040, 0.028), Vector3(0.010, 0.066, 0.005), "silver", -4],
	]},
	"bomb": {muzzle = Vector3.ZERO, fore = Vector3(-0.10, 0.0, -0.02), len = 0.3, bomb = true, parts = [
		["b", Vector3(0, 0, 0), Vector3(0.24, 0.060, 0.17), "tan", 0],
		["b", Vector3(-0.075, 0.034, 0.0), Vector3(0.065, 0.020, 0.15), "dark", 0],
		["b", Vector3(0.0, 0.034, 0.0), Vector3(0.065, 0.020, 0.15), "dark", 0],
		["b", Vector3(0.080, 0.036, 0.0), Vector3(0.070, 0.026, 0.13), "steel", 0],
		["b", Vector3(0.080, 0.050, -0.035), Vector3(0.052, 0.006, 0.032), "screen", 0],
		["b", Vector3(0.080, 0.050, 0.020), Vector3(0.050, 0.006, 0.050), "white", 0],
		["c", Vector3(-0.036, 0.046, 0.0), Vector3(0.004, 0.004, 0.14), "red", 0],
		["b", Vector3(0.108, 0.054, -0.058), Vector3(0.010, 0.010, 0.010), "led", 0],
		["b", Vector3(-0.055, 0.002, 0), Vector3(0.018, 0.068, 0.176), "dark", 0],
		["b", Vector3(0.030, 0.002, 0), Vector3(0.018, 0.068, 0.176), "dark", 0],
	]},
}

const FP_FOV := 58.0
const FP_LAYER := 2      # 第一人称模型单独一层，由专用灯照亮

static var _cache := {}

var id := ""
var muzzle := Vector3.ZERO
var fore := Vector3.ZERO
var mag: MeshInstance3D
var slide: MeshInstance3D

static func _part_mesh(p: Array) -> ArrayMesh:
	var s: Vector3 = p[2]
	if p[0] == "b":
		return MeshKit.bevel_box(s, minf(0.004, minf(s.x, minf(s.y, s.z)) * 0.28))
	return MeshKit.cylinder(s.x, s.y, s.z, 14)

static func _part_xf(p: Array) -> Transform3D:
	var b := Basis(Vector3.RIGHT, deg_to_rad(float(p[4])))
	if p[0] == "c":
		b = b * Basis(Vector3.RIGHT, -PI / 2)
	return Transform3D(b, p[1])

static func material(k: String, fp: bool) -> StandardMaterial3D:
	var key := k + str(fp)
	if _cache.has(key):
		return _cache[key]
	var c: Array = PAL[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = c[0]
	m.roughness = c[1]
	m.metallic = c[2]
	if k == "led" or k == "screen":
		m.emission_enabled = true
		m.emission = c[0]
		m.emission_energy_multiplier = 1.6
	if fp:
		make_fp(m)
	_cache[key] = m
	return m

## 第一人称材质：压缩深度避免枪插进墙里，并固定视角
static func make_fp(m: BaseMaterial3D) -> void:
	m.use_z_clip_scale = true
	m.z_clip_scale = 0.12
	m.use_fov_override = true
	m.fov_override = FP_FOV
	m.disable_receive_shadows = true

static func _merged(gid: String, group: String, fp: bool) -> ArrayMesh:
	var key := "%s/%s/%s" % [gid, group, fp]
	if _cache.has(key):
		return _cache[key]
	var by := {}
	for p: Array in GUNS[gid][group]:
		if not by.has(p[3]):
			by[p[3]] = SurfaceTool.new()
			by[p[3]].begin(Mesh.PRIMITIVE_TRIANGLES)
		by[p[3]].append_from(_part_mesh(p), 0, _part_xf(p))
	var am := ArrayMesh.new()
	for k: String in by:
		var st: SurfaceTool = by[k]
		st.commit(am)
		am.surface_set_material(am.get_surface_count() - 1, material(k, fp))
	_cache[key] = am
	return am

static func create(gid: String, fp := false) -> WeaponModel:
	var n := WeaponModel.new()
	n.id = gid
	var g: Dictionary = GUNS[gid]
	n.muzzle = g.muzzle
	n.fore = g.fore
	n._add(_merged(gid, "parts", fp), fp)
	if g.has("mag"):
		n.mag = n._add(_merged(gid, "mag", fp), fp)
	if g.has("slide"):
		n.slide = n._add(_merged(gid, "slide", fp), fp)
	return n

func _add(m: Mesh, fp: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.ignore_occlusion_culling = true
	if fp:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = FP_LAYER
	add_child(mi)
	return mi

## 在 CanvasItem 上画侧面剪影；枪口朝左。rect 内等比适配。
static func draw_icon(ci: CanvasItem, gid: String, rect: Rect2, color: Color) -> void:
	if not GUNS.has(gid):
		return
	var key := "icon/" + gid
	if not _cache.has(key):
		var polys: Array[PackedVector2Array] = []
		var bounds := Rect2()
		var first := true
		var g: Dictionary = GUNS[gid]
		for grp in ["parts", "mag", "slide"]:
			for p: Array in g.get(grp, []):
				var s: Vector3 = p[2]
				var hz := s.z * 0.5
				var h0 := s.y * 0.5
				var h1 := s.y * 0.5
				var pts := PackedVector2Array()
				if p[0] == "c":
					pts = [Vector2(-hz, -s.x), Vector2(hz, -s.y), Vector2(hz, s.y), Vector2(-hz, s.x)]
				elif p[0] == "v":
					pts = [Vector2(-s.x, -s.z * 0.5), Vector2(s.x, -s.z * 0.5), Vector2(s.y, s.z * 0.5), Vector2(-s.y, s.z * 0.5)]
				else:
					pts = [Vector2(-hz, -h0), Vector2(hz, -h1), Vector2(hz, h1), Vector2(-hz, h0)]
				var a := -deg_to_rad(float(p[4]))
				for i in pts.size():
					var q := pts[i].rotated(a) + Vector2(p[1].z, -p[1].y)
					pts[i] = q
					if first:
						bounds = Rect2(q, Vector2.ZERO)
						first = false
					bounds = bounds.expand(q)
				polys.append(pts)
		_cache[key] = [polys, bounds]
	var c: Array = _cache[key]
	var b: Rect2 = c[1]
	var k := minf(rect.size.x / b.size.x, rect.size.y / b.size.y)
	var off := rect.position + rect.size * 0.5 - (b.position + b.size * 0.5) * k
	for poly: PackedVector2Array in c[0]:
		var o := PackedVector2Array()
		for v in poly:
			o.append(v * k + off)
		ci.draw_colored_polygon(o, color)
