## The level display's roll from the gyroscope and gravity (phone only; used by
## TiltInput for the display, never for steering).
##
## Android's gravity sensor is itself a filtered signal delivered at about
## 50 Hz, so a picture turned by it trails the hand. Here the gyroscope's turn
## rate about the screen normal gives the fast part (integrated per rendered
## frame), the gravity roll pulls it back slowly (with a bias estimate) so it
## cannot drift, and display() predicts ahead by a lead time (roll + rate * lead
## + acceleration * lead^2 / 2) for the sensor-to-screen delay.
##
## The gyroscope's axis and sign are found while running, not assumed (Godot
## 4.7's Android code passes the gyroscope unnegated and the gravity negated,
## which makes the roll rate -z, but nobody has checked that on a phone): the
## rate of change of the gravity roll and each axis's rate (low-passed by
## GRAVITY_LAG to match the gravity sensor's own lag, both smoothed by
## RATE_SMOOTH) are correlated over the last MEMORY seconds; once the phone has
## turned enough (MIN_RATE), an axis whose correlation is LOCK_CORR or better
## with a gain near 1 (LOCK_GAIN) is used, with the sign of that correlation,
## and dropped again if it falls below UNLOCK_CORR or out of KEEP_GAIN. Until
## then, without a gyroscope, or once dropped, display() returns the
## gravity-only roll it is given unchanged; changes between the two are
## blended over BLEND_TIME. (Preloaded where used, no class_name: the global
## class cache is only rebuilt by the editor.)
extends RefCounted

## Pull of the fused roll toward the gravity roll (1/s): CORRECT_STILL while
## the phone turns slower than STILL_RATE (rad/s; the gravity roll is then not
## lagging, so it may pull hard and settle the picture), CORRECT_MOVE at and
## above it, blended in between. The gravity roll is compared with the fused
## roll low-passed by GRAVITY_LAG, so its lag does not pull the picture back.
## The gyro bias estimate's gain (1/s^2) and limit (rad/s).
const CORRECT_STILL: float = 4.0
const CORRECT_MOVE: float = 1.0
const STILL_RATE: float = 0.1
const BIAS_RATE: float = 0.5
const BIAS_MAX: float = 0.08
## The gravity sensor's assumed own lag (s): the gyro rate is low-passed by it
## for the detection's comparison, the fused roll for the correction's.
const GRAVITY_LAG: float = 0.04
## Axis detection: smoothing of both rates (s), memory (s), the RMS turn rate
## over the memory needed to decide (rad/s), correlation to lock and to drop,
## the gain (gravity roll rate / gyro rate) to lock and to keep, and how often
## it decides (s).
const RATE_SMOOTH: float = 0.05
const MEMORY: float = 3.0
const MIN_RATE: float = 0.15
const LOCK_CORR: float = 0.9
const UNLOCK_CORR: float = 0.6
const LOCK_GAIN: Vector2 = Vector2(0.75, 1.33)
const KEEP_GAIN: Vector2 = Vector2(0.5, 2.0)
const DECIDE_EVERY: float = 0.25
## Gyro sample interval: the starting estimate (s; Godot asks for
## SENSOR_DELAY_GAME, 50 Hz) and its limits; the acceleration's limit and the
## size below which it is taken as noise while the phone is still (rad/s^2).
const SAMPLE_DT: float = 0.02
const SAMPLE_DT_RANGE: Vector2 = Vector2(0.004, 0.05)
const ACC_MAX: float = 100.0
const ACC_NOISE: float = 3.0
## Blend between the gravity-only roll and the fused one (s).
const BLEND_TIME: float = 0.3
## Gravity shorter than this (m/s^2) in the screen plane gives no roll (flat).
const MIN_UPRIGHT: float = 0.3

## True while the gyroscope is in use; its axis (0 x, 1 y, 2 z) and sign
## (roll rate = axis_sign * gyro[axis]), -1 / 0 until found.
var locked: bool = false
var axis: int = -1
var axis_sign: float = 0.0
## The fused roll (radians, positive = right side down, unflipped, unfaded),
## its rate (rad/s, bias removed), acceleration (rad/s^2) and the bias (rad/s).
var roll: float = 0.0
var rate: float = 0.0
var acc: float = 0.0
var bias: float = 0.0
## The gravity roll last seen (radians) and whether a gyroscope has ever
## reported anything.
var gravity_roll: float = 0.0
var has_gyro: bool = false
## Seconds since the first update, when an axis was last taken, and the
## detection's latest figures for the best axis (correlation, gain).
var time: float = 0.0
var locked_at: float = -1.0
var best_corr: float = 0.0
var best_gain: float = 0.0
## 0 = gravity only, 1 = fused (moves over BLEND_TIME).
var mix: float = 0.0
## The tunables above, as fields (studies change them; the game does not).
var correct_still: float = CORRECT_STILL
var correct_move: float = CORRECT_MOVE
var still_rate: float = STILL_RATE
var bias_rate: float = BIAS_RATE
var gravity_lag: float = GRAVITY_LAG
var acc_gain: float = 1.0

var _started: bool = false
var _w_lp := Vector3.ZERO
var _rg: float = 0.0
var _ri := Vector3.ZERO
var _sgg: float = 0.0
var _sii := Vector3.ZERO
var _sgi := Vector3.ZERO
var _decide_t: float = 0.0
var _w_raw := Vector3.ZERO
var _w_prev: float = 0.0
var _since_sample: float = 0.0
var _sample_dt: float = SAMPLE_DT
var _roll_lp: float = 0.0


## One rendered frame: gravity and gyroscope (screen axes, as Input reports
## them) and the frame's delta.
func update(g: Vector3, w: Vector3, dt: float) -> void:
	if dt <= 0.0:
		return
	time += dt
	var dg := 0.0
	if Vector2(g.x, g.y).length() >= MIN_UPRIGHT:
		var gr := atan2(g.x, -g.y)
		if not _started:
			_started = true
			gravity_roll = gr
			roll = gr
			_roll_lp = gr
		dg = wrapf(gr - gravity_roll, -PI, PI)
		gravity_roll = gr
	# A new gyro sample (the value changed): its interval.
	var fresh := w != _w_raw
	_since_sample += dt
	if fresh:
		if w != Vector3.ZERO:
			has_gyro = true
		if _w_raw != Vector3.ZERO:
			_sample_dt = clampf(lerpf(_sample_dt, _since_sample, 0.1), SAMPLE_DT_RANGE.x, SAMPLE_DT_RANGE.y)
		_since_sample = 0.0
		_w_raw = w
	_detect(dg, w, dt)
	# Fusion.
	if locked:
		var sw := axis_sign * w[axis] - bias
		if fresh:
			acc = clampf((sw - _w_prev) / _sample_dt, -ACC_MAX, ACC_MAX)
			_w_prev = sw
		roll += sw * dt
		_roll_lp = lerpf(_roll_lp, roll, 1.0 - exp(-dt / maxf(gravity_lag, 0.001)))
		var e := wrapf(gravity_roll - _roll_lp, -PI, PI)
		var k := lerpf(correct_still, correct_move, clampf(absf(sw) / maxf(still_rate, 1e-6), 0.0, 1.0))
		var c := e * (1.0 - exp(-k * dt))
		roll += c
		_roll_lp += c
		bias = clampf(bias - e * bias_rate * dt, -BIAS_MAX, BIAS_MAX)
		rate = sw
	else:
		roll = gravity_roll # the blend out ends on the gravity roll
		_roll_lp = roll
		rate = 0.0
		acc = 0.0
	mix = move_toward(mix, 1.0 if locked else 0.0, dt / BLEND_TIME)


## The display roll (radians, unflipped): `gravity_display` (the gravity-only
## roll, already faded) unchanged while the gyroscope is not in use, else the
## fused roll predicted `lead` seconds ahead, times `fade` (the same flat-phone
## fade), blended in over BLEND_TIME.
func display(gravity_display: float, lead: float, fade: float) -> float:
	if mix <= 0.0:
		return gravity_display
	# The acceleration term only when it stands out of the gyro's noise or the
	# phone is turning (held still it would only add jitter).
	var a := acc * clampf(maxf(absf(rate) / maxf(still_rate, 1e-6), absf(acc) / ACC_NOISE - 1.0), 0.0, 1.0)
	var p := (roll + rate * lead + 0.5 * acc_gain * a * lead * lead) * fade
	return lerpf(gravity_display, p, mix)


## Tests: use `ax` with `sg` from now on, as if found (the detection may drop it).
func force_lock(ax: int, sg: float) -> void:
	_take(ax, sg)


## The detection: smoothed rates, their decayed correlations, and every
## DECIDE_EVERY s the decision.
func _detect(dg: float, w: Vector3, dt: float) -> void:
	_w_lp = _w_lp.lerp(w, 1.0 - exp(-dt / maxf(gravity_lag, 0.001)))
	var a := 1.0 - exp(-dt / RATE_SMOOTH)
	_rg = lerpf(_rg, dg / dt, a)
	_ri = _ri.lerp(_w_lp, a)
	var k := exp(-dt / MEMORY)
	_sgg = _sgg * k + _rg * _rg * dt
	_sii = _sii * k + _ri * _ri * dt
	_sgi = _sgi * k + _ri * _rg * dt
	_decide_t += dt
	if _decide_t < DECIDE_EVERY or not has_gyro:
		return
	_decide_t = 0.0
	var best := -1
	var bc := 0.0
	for i in 3:
		if _sii[i] <= 1e-12:
			continue
		var c := _sgi[i] / sqrt(_sgg * _sii[i] + 1e-18)
		if absf(c) > absf(bc):
			bc = c
			best = i
	best_corr = bc
	best_gain = _sgi[best] / _sii[best] if best >= 0 else 0.0
	# Enough turning over the memory (as an RMS rate) to decide anything.
	if _sgg < MIN_RATE * MIN_RATE * MEMORY:
		return
	if locked:
		var c := axis_sign * _sgi[axis] / sqrt(_sgg * _sii[axis] + 1e-18)
		var gain := axis_sign * _sgi[axis] / maxf(_sii[axis], 1e-12)
		if c < UNLOCK_CORR or gain < KEEP_GAIN.x or gain > KEEP_GAIN.y:
			locked = false # back to gravity only; may take an axis again below
	if not locked and best >= 0 and absf(bc) >= LOCK_CORR:
		var g := absf(best_gain)
		if g >= LOCK_GAIN.x and g <= LOCK_GAIN.y:
			_take(best, signf(bc))


func _take(ax: int, sg: float) -> void:
	var changed := ax != axis or sg != axis_sign
	if changed:
		bias = 0.0
	locked = true
	axis = ax
	axis_sign = sg
	locked_at = time
	if mix <= 0.0 or changed:
		roll = gravity_roll
		_roll_lp = roll
	acc = 0.0
	_w_prev = axis_sign * _w_raw[axis]
	rate = _w_prev
