extends Node
## Autoload "Weather". What the sky is doing, what it will do, and how wet or
## snowed-on the world is. Tunables live in res://data/config/weather.tres.
##
## Each game day has a forecast of four 6-hour blocks (night, morning,
## afternoon, evening) rolled from a per-save seed and the season, so the
## forecast is stable and can be shown ahead of time. Live values blend toward
## the current block; wetness, puddles and snow cover build up and fade away
## with game time, so sleeping through a snowy night leaves a white morning.
##
## Visuals read the smoothed values below. The shared material layer
## (assets/shaders/weather.gdshaderinc) reads them as global shader uniforms,
## WeatherFX in the scene draws rain, snow, splashes and lightning, and
## DayNightCycle dims the sun and greys the sky by `overcast`.
##
## Debug builds: F9 cycles forced weather (auto, clear, cloudy, rain, storm,
## snow), F10 jumps wetness, puddles and snow cover to where they are heading.

signal kind_changed(kind: int)
signal forced_changed(kind: int)

enum Kind { CLEAR, CLOUDY, RAIN, STORM, SNOW }
enum Season { WINTER, SPRING, SUMMER, FALL }

const KIND_NAMES: Array[String] = ["Clear", "Cloudy", "Rain", "Thunderstorm", "Snow"]
const SEASON_NAMES: Array[String] = ["Winter", "Spring", "Summer", "Fall"]
const BLOCK_NAMES: Array[String] = ["Overnight", "Morning", "Afternoon", "Evening"]
const BLOCK_HOURS := 6
const CONFIG_PATH := "res://data/config/weather.tres"

var config: WeatherConfig
## Seed for this save's forecasts.
var seed_base: int = 1906
## Forced weather kind, or -1 to follow the forecast. Not saved.
var forced: int = -1

# Simulated values, stepped once per game minute.
var _sim := {"overcast": 0.0, "rain": 0.0, "snowfall": 0.0, "storm": 0.0,
	"wetness": 0.0, "puddles": 0.0, "snow_cover": 0.0}

## Smoothed live values (0..1) that visuals read every frame.
var overcast := 0.0
## How hard it is raining right now.
var rain := 0.0
## How hard it is snowing right now.
var snowfall := 0.0
## 1 in a thunderstorm (lightning).
var storm := 0.0
var wetness := 0.0
var puddles := 0.0
var snow_cover := 0.0
## Wind in metres per second on world x/z. Slants rain and drifts snow.
var wind := Vector2(1.2, 0.5)

var _kind := -1
var _forecast_cache := {}


func _ready() -> void:
	config = load(CONFIG_PATH) as WeatherConfig
	if config == null:
		push_warning("Weather: %s missing, using defaults" % CONFIG_PATH)
		config = WeatherConfig.new()
	reset_to_defaults()
	SaveManager.register("weather", self)
	GameClock.minute_passed.connect(_on_minute)


func _process(delta: float) -> void:
	var k := 1.0 - exp(-delta * 2.5)
	overcast = lerpf(overcast, _sim.overcast, k)
	rain = lerpf(rain, _sim.rain, k)
	snowfall = lerpf(snowfall, _sim.snowfall, k)
	storm = lerpf(storm, _sim.storm, k)
	wetness = lerpf(wetness, _sim.wetness, k)
	puddles = lerpf(puddles, _sim.puddles, k)
	snow_cover = lerpf(snow_cover, _sim.snow_cover, k)
	RenderingServer.global_shader_parameter_set(&"weather_wet", wetness)
	RenderingServer.global_shader_parameter_set(&"weather_puddles", puddles)
	RenderingServer.global_shader_parameter_set(&"weather_snow", snow_cover)
	RenderingServer.global_shader_parameter_set(&"weather_rain", rain)
	RenderingServer.global_shader_parameter_set(&"tree_season", tree_season())


func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F9:
				var next := forced + 1
				set_forced(next if next < Kind.size() else -1)
				print("Weather: ", "auto (" + kind_name(current_kind()) + ")" if forced < 0 else kind_name(forced))
			KEY_F10:
				settle()
				print("Weather: settled at wet %.2f, puddles %.2f, snow %.2f" % [_sim.wetness, _sim.puddles, _sim.snow_cover])


# --- Queries ---

## The weather kind right now (forced or from the forecast).
func current_kind() -> int:
	if forced >= 0:
		return forced
	return forecast(GameClock.day)[GameClock.hour / BLOCK_HOURS]


func kind_name(kind: int) -> String:
	return KIND_NAMES[clampi(kind, 0, KIND_NAMES.size() - 1)]


func season(day: int = -1) -> int:
	if day < 0:
		day = GameClock.day
	return posmod((day - 1) / maxi(config.season_days, 1) + config.start_season, 4)


## How the trees look through the year, for assets/shaders/tree.gdshader:
## x = share of leaves on the trees, y = autumn colour, z = fresh spring green.
## Fall turns the leaves over its first half and drops most of them in its last third;
## winter is bare; spring leafs out over its first half.
func tree_season() -> Vector3:
	var days := maxi(config.season_days, 1)
	var f := (float(posmod(GameClock.day - 1, days)) + GameClock.minute_of_day / 1440.0) / days
	match season():
		Season.WINTER:
			return Vector3(0.0, 1.0, 0.0)
		Season.SPRING:
			return Vector3(smoothstep(0.0, 0.5, f) * 0.9 + 0.1, 0.0, 1.0 - smoothstep(0.4, 1.0, f))
		Season.FALL:
			return Vector3(1.0 - smoothstep(0.6, 1.0, f) * 0.85, smoothstep(0.05, 0.6, f), 0.0)
	return Vector3(1.0, 0.0, 0.0)


func season_name(day: int = -1) -> String:
	return SEASON_NAMES[season(day)]


## Four weather kinds for the day's 6-hour blocks. Stable for a given save seed.
func forecast(day: int) -> Array[int]:
	if _forecast_cache.has(day):
		return _forecast_cache[day]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_base, day])
	var odds := _odds(season(day))
	var out: Array[int] = []
	var prev := _pick(rng, odds)
	for b in 24 / BLOCK_HOURS:
		var k := prev if rng.randf() < config.persistence else _pick(rng, odds)
		out.append(k)
		prev = k
	_forecast_cache[day] = out
	return out


## How hard it rains or snows in a block (0.35..1), stable like the forecast.
func intensity(day: int, block: int) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_base, day, block, "i"])
	return rng.randf_range(0.35, 1.0)


## Low and high for the day in Fahrenheit, nudged by the weather.
func temperature_range(day: int) -> Vector2:
	var base := config.temps_f[season(day)]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_base, day, "t"])
	var shift := rng.randf_range(-5.0, 5.0)
	var f := forecast(day)
	if f.has(Kind.SNOW):
		shift -= 4.0
	if f.count(Kind.CLEAR) >= 3:
		shift += 3.0
	return Vector2(roundf(base.x + shift), roundf(base.y + shift))


## Temperature now, in Fahrenheit: coldest at 5 AM, warmest at 3 PM.
func temperature_now() -> float:
	var r := temperature_range(GameClock.day)
	var h := GameClock.get_day_fraction() * 24.0
	var t := 0.5 - 0.5 * cos((h - 5.0) / 10.0 * PI) if h >= 5.0 and h <= 15.0 \
		else 0.5 + 0.5 * cos(fposmod(h - 15.0, 24.0) / 14.0 * PI)
	return roundf(lerpf(r.x, r.y, t))


# --- Control ---

## Forces a weather kind (-1 goes back to the forecast).
func set_forced(kind: int) -> void:
	forced = clampi(kind, -1, Kind.size() - 1)
	forced_changed.emit(forced)
	_step(0.0)


## Jumps the slow values (wetness, puddles, snow cover) and the blends to where
## the current weather is taking them. For testing and for loading into a scene.
func settle() -> void:
	var tgt := _targets()
	_sim.overcast = tgt.overcast
	_sim.rain = tgt.rain
	_sim.snowfall = tgt.snowfall
	_sim.storm = tgt.storm
	if tgt.rain > 0.0:
		_sim.wetness = 1.0
		_sim.puddles = clampf(tgt.rain * 1.2, 0.0, 1.0)
		_sim.snow_cover = 0.0
	elif tgt.snowfall > 0.0:
		_sim.snow_cover = 1.0
		_sim.wetness = 0.3
		_sim.puddles = 0.0
	else:
		# Dry weather: the streets are dry and the snow is gone.
		_sim.wetness = 0.0
		_sim.puddles = 0.0
		_sim.snow_cover = 0.0
	snap()


## Puts the smoothed values right on the simulated ones (no fade).
func snap() -> void:
	overcast = _sim.overcast
	rain = _sim.rain
	snowfall = _sim.snowfall
	storm = _sim.storm
	wetness = _sim.wetness
	puddles = _sim.puddles
	snow_cover = _sim.snow_cover
	_process(0.0)


# --- Simulation ---

func _on_minute(_day: int, _hour: int, _minute: int) -> void:
	_step(1.0)


func _targets() -> Dictionary:
	var kind := current_kind()
	var block := GameClock.hour / BLOCK_HOURS
	var amount := 1.0 if forced >= 0 else intensity(GameClock.day, block)
	var t := {"overcast": config.overcast_by_kind[kind], "rain": 0.0, "snowfall": 0.0, "storm": 0.0}
	match kind:
		Kind.RAIN:
			t.rain = amount * 0.75
		Kind.STORM:
			t.rain = 1.0
			t.storm = 1.0
		Kind.SNOW:
			t.snowfall = amount
	return t


func _step(minutes: float) -> void:
	var kind := current_kind()
	if kind != _kind:
		_kind = kind
		kind_changed.emit(kind)
	if minutes <= 0.0:
		return
	var tgt := _targets()
	var blend := minutes / maxf(config.blend_minutes, 0.01)
	for key in ["overcast", "rain", "snowfall", "storm"]:
		_sim[key] = move_toward(_sim[key], tgt[key], blend)
	var r: float = _sim.rain
	var s: float = _sim.snowfall
	# Snow builds while it snows; rain and warm seasons melt it, which wets things.
	var melt_min := config.snow_melt_minutes_winter if season() == Season.WINTER else config.snow_melt_minutes
	var cover: float = _sim.snow_cover
	if s > 0.02:
		cover += s * minutes / config.snow_build_minutes
	else:
		var melt := minutes / melt_min * (1.0 + r * 4.0)
		_sim.wetness = maxf(_sim.wetness, minf(cover, 0.7) if cover > 0.05 else 0.0)
		cover -= melt
	_sim.snow_cover = clampf(cover, 0.0, 1.0)
	# Rain soaks things fast; they dry slowly (snow keeps them damp).
	if r > 0.02:
		_sim.wetness = minf(1.0, _sim.wetness + r * minutes / config.wet_minutes)
		var cap := minf(1.0, r * 1.2)
		if _sim.wetness > 0.6 and _sim.puddles < cap:
			_sim.puddles = minf(cap, _sim.puddles + r * minutes / config.puddle_fill_minutes)
	else:
		var floor_wet := 0.25 if (s > 0.02 or _sim.snow_cover > 0.3) else 0.0
		_sim.wetness = maxf(floor_wet, _sim.wetness - minutes / config.dry_minutes)
		_sim.puddles = maxf(0.0, _sim.puddles - minutes / config.puddle_dry_minutes)
	# Puddles freeze over (and hide) under snow.
	if _sim.snow_cover > 0.5:
		_sim.puddles = maxf(0.0, _sim.puddles - minutes / 30.0)


func _odds(s: int) -> PackedFloat32Array:
	match s:
		Season.WINTER: return config.winter_odds
		Season.SPRING: return config.spring_odds
		Season.SUMMER: return config.summer_odds
	return config.fall_odds


func _pick(rng: RandomNumberGenerator, odds: PackedFloat32Array) -> int:
	var total := 0.0
	for o in odds:
		total += o
	var x := rng.randf() * total
	for i in odds.size():
		x -= odds[i]
		if x <= 0.0:
			return i
	return Kind.CLEAR


# --- Save ---

func reset_to_defaults() -> void:
	seed_base = randi()
	_forecast_cache.clear()
	forced = -1
	_kind = -1
	for k in _sim:
		_sim[k] = 0.0
	settle()


func get_save_data() -> Dictionary:
	var d := {"seed": seed_base}
	for k in _sim:
		d[k] = _sim[k]
	return d


func load_save_data(data: Dictionary) -> void:
	seed_base = int(data.get("seed", seed_base))
	_forecast_cache.clear()
	for k in _sim:
		_sim[k] = float(data.get(k, 0.0))
	_kind = -1
	_step(0.0)
	snap()
