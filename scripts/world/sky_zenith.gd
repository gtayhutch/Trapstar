extends RefCounted
## CPU copy of trapstar_sky.gdshader's clear_sky() for the straight-up direction.
## The clouds and cirrus are lit by the zenith colour; it is the same for every pixel,
## so DayNightCycle works it out here once per sky refresh and hands it to the shader
## (uniform zenith_color) instead of every pixel ray-marching it again.
## Keep in step with the shader's atmosphere code.

const RE := 6360.0
const RA := 6460.0
const CAM_H := 0.2
const BETA_R := Vector3(5.802e-3, 13.558e-3, 33.1e-3)
const BETA_O := Vector3(0.650e-3, 1.881e-3, 0.085e-3)
const BETA_M := 3.996e-3
const BETA_M_EXT := 4.40e-3
const STEPS := 6
const LIGHT_STEPS := 3
## The shader's own defaults, for parameters the material leaves unset.
const DEFAULTS := {
	"sun_dir": Vector3(0.0, 0.7, 0.7), "moon_dir": Vector3(0.0, -0.7, -0.7), "sun_intensity": 22.0,
	"moon_intensity": 0.05, "moon_phase_lit": 1.0, "exposure": 0.055, "haze": 1.4, "multi_scatter": 0.35,
	"night_sky_color": Color(0.016, 0.022, 0.045), "city_glow_color": Color(0.88, 0.76, 0.66), "city_glow": 0.0,
}


## Reads the parameters color() needs from the sky material.
static func params_of(mat: ShaderMaterial) -> Dictionary:
	var p := {}
	for key: String in DEFAULTS:
		var v: Variant = mat.get_shader_parameter(key)
		p[key] = v if v != null else DEFAULTS[key]
	return p


## p: the sky material's parameters (sun_dir, moon_dir, sun_intensity, moon_intensity,
## moon_phase_lit, exposure, haze, multi_scatter, night_sky_color, city_glow_color, city_glow).
static func color(p: Dictionary) -> Color:
	var up := Vector3.UP
	var haze: float = p.haze
	var multi: float = p.multi_scatter
	var sun_i: float = p.sun_intensity
	var sun_dir: Vector3 = p.sun_dir
	var col: Vector3 = _atmosphere(up, sun_dir.normalized(), haze, multi, STEPS, LIGHT_STEPS) * sun_i
	var moon_dir: Vector3 = p.moon_dir
	var moon_amt: float = float(p.moon_intensity) * float(p.moon_phase_lit)
	if moon_dir.y > -0.1 and moon_amt > 0.0:
		col += _atmosphere(up, moon_dir.normalized(), haze, multi, maxi(STEPS / 2, 4), 2) * sun_i * moon_amt
	col *= float(p.exposure)
	# source_color uniforms reach the shader converted to linear.
	var night := _color(p.night_sky_color).srgb_to_linear()
	var glow := _color(p.city_glow_color).srgb_to_linear()
	col += Vector3(night.r, night.g, night.b) * 0.75
	col += Vector3(glow.r, glow.g, glow.b) * float(p.city_glow) * (0.12 + 0.88 * exp(-7.0)) * 0.11
	return Color(col.x, col.y, col.z)


static func _color(v: Variant) -> Color:
	if v is Vector3:
		return Color(v.x, v.y, v.z)
	return v as Color


static func _shell(h: float, d: Vector3, hs: float) -> float:
	var r := RE + h
	var b := r * d.y
	var c := (h - hs) * (2.0 * RE + h + hs)
	var disc := b * b - c
	if disc < 0.0:
		return -1.0
	var s := sqrt(disc)
	return -b - s if c > 0.0 else -b + s


static func _densities(h: float, haze: float) -> Vector3:
	return Vector3(exp(-h / 8.0), exp(-h / 1.2) * haze, maxf(0.0, 1.0 - absf(h - 25.0) / 15.0))


static func _extinction(d: Vector3) -> Vector3:
	return BETA_R * d.x + Vector3.ONE * BETA_M_EXT * d.y + BETA_O * d.z


static func _exp3(v: Vector3) -> Vector3:
	return Vector3(exp(v.x), exp(v.y), exp(v.z))


static func _light_trans(p: Vector3, l: Vector3, steps: int, haze: float) -> Vector3:
	var r := p.length()
	var h := r - RE
	var mu := (p / r).dot(l)
	var mu_hor := -sqrt(maxf(0.0, 1.0 - (RE / r) * (RE / r)))
	var lit := smoothstep(mu_hor - 0.012, mu_hor + 0.004, mu)
	if lit <= 0.0:
		return Vector3.ZERO
	var t_top := maxf(_shell(h, Vector3(0.0, mu, 0.0) + Vector3(sqrt(maxf(0.0, 1.0 - mu * mu)), 0.0, 0.0), RA - RE), 0.0)
	var od := Vector3.ZERO
	var prev := 0.0
	for i in range(1, steps + 1):
		var f := float(i) / steps
		var t := t_top * f * f
		var q := p + l * (0.5 * (t + prev))
		od += _extinction(_densities(q.length() - RE, haze)) * (t - prev)
		prev = t
	return _exp3(-od) * lit


static func _atmosphere(d: Vector3, l: Vector3, haze: float, multi: float, steps: int, lsteps: int) -> Vector3:
	var o := Vector3(0.0, RE + CAM_H, 0.0)
	var t_max := _shell(CAM_H, d, RA - RE)
	var mu := d.dot(l)
	var sum_r := Vector3.ZERO
	var sum_m := Vector3.ZERO
	var sum_ms := Vector3.ZERO
	var od := Vector3.ZERO
	var prev := 0.0
	for i in range(1, steps + 1):
		var f := float(i) / steps
		var t := t_max * f * f
		var dt := t - prev
		var p := o + d * (0.5 * (t + prev))
		prev = t
		var dens := _densities(p.length() - RE, haze)
		var ext := _extinction(dens) * dt
		var tv := _exp3(-(od + ext * 0.5))
		od += ext
		var tl := _light_trans(p, l, lsteps, haze)
		var w := tv * tl * dt
		sum_r += w * dens.x
		sum_m += w * dens.y
		sum_ms += tv * dt * (BETA_R * dens.x + Vector3.ONE * BETA_M * dens.y) * tl.dot(Vector3.ONE * 0.333)
	var g := 0.78
	var g2 := g * g
	var phase_r := 3.0 / (16.0 * PI) * (1.0 + mu * mu)
	var phase_m := 3.0 / (8.0 * PI) * (1.0 - g2) * (1.0 + mu * mu) / ((2.0 + g2) * pow(maxf(1.0 + g2 - 2.0 * g * mu, 1e-4), 1.5))
	return sum_r * BETA_R * phase_r + sum_m * BETA_M * phase_m + sum_ms * multi / (4.0 * PI)
