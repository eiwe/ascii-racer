## The phone build's switch and its phone-only sizes. Everything phone-specific
## asks Mobile.active(): true on a phone (the OS feature "mobile", the Android
## export) and on the desktop with the test flag `-- --mobile`, which runs the
## phone layout and input in a window (touch from the mouse, tilt from the
## pointer or the left stick). Desktop and web never see any of it.
class_name Mobile
extends RefCounted

## Phone glyph size: this many text rows on the layout height (1080 high: 18 px).
const DEFAULT_ROWS: int = 60
## The layout's reference shape, width : height. Phone sizes (glyphs, text,
## buttons, the slider's travel, the view to the sides) come from the window
## height when the window is this wide or wider (every ordinary phone), and
## from the height of a window of this shape and the same width when it is
## narrower (an unfolded foldable, a tablet): see layout_height().
const LAYOUT_ASPECT_W: int = 16
const LAYOUT_ASPECT_H: int = 9
## The pause menu's GLYPH SIZE steps through rows in these steps.
const ROWS_STEP: int = 6
const MIN_ROWS: int = 30
const MAX_ROWS: int = 96
## UI scale (HUD and panel text, buttons): 1.0 at this window height.
const UI_REF_HEIGHT: float = 420.0
## Level display: the largest turn of the picture (degrees); beyond it the
## picture turns with the phone. `-- --levelmax=<deg>` overrides it (tests).
const LEVEL_MAX_DEG: float = 30.0
## Level display: its prediction lead steps (ms; the pause menu's LEVEL DISPLAY
## row is OFF or one of these, saved as [phone] level = false or the ms) and the
## default, which a saved `level = true` from before the steps also means. The
## lead only acts once the gyroscope is found (LevelFusion).
const LEVEL_LEADS_MS: PackedInt32Array = [0, 20, 40, 60, 80, 100]
const LEVEL_LEAD_DEFAULT_MS: int = 60
## Touch steering schemes (the pause menu's CONTROLS, [phone] controls), in
## menu order; the first is the default.
const CONTROLS: PackedStringArray = ["slider", "buttons", "split", "tilt"]
## Driving aids ([phone] keys, pause menu): defaults, ranges and steps. Each
## has a value that turns it off: grip margin 0, steer assist 0, brake assist off.
const GRIP_MARGIN_DEFAULT: float = 1.15
const GRIP_MARGIN_RANGE: Vector3 = Vector3(1.0, 1.6, 0.05) ## min, max, step (and 0 = OFF below the min)
const GRIP_ON_KEYS_DEFAULT: bool = true ## the grip-limited lock for BUTTONS / SPLIT too
const STEER_ASSIST_DEFAULT: float = 0.5
const STEER_ASSIST_RANGE: Vector3 = Vector3(0.0, 1.0, 0.25)
const BRAKE_ASSIST_DEFAULT: bool = true
const CORNER_SPEED_DEFAULT: float = 1.0
const CORNER_SPEED_RANGE: Vector3 = Vector3(0.8, 1.2, 0.05)
const SENSITIVITY_DEFAULT: float = 1.0
const SENSITIVITY_RANGE: Vector3 = Vector3(0.5, 2.0, 0.1)


## A [phone] value stepped by `dir` steps within its range (rounded to the step).
static func step_value(v: float, dir: int, range: Vector3) -> float:
	return clampf(snappedf(v + dir * range.z, range.z), range.x, range.y)


static func level_max_deg() -> float:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--levelmax="):
			return arg.trim_prefix("--levelmax=").to_float()
	return LEVEL_MAX_DEG


## The level display's lead (ms) from its saved value: -1 = OFF (false), the
## default for true (the setting before the lead steps) or anything unknown,
## else the nearest step.
static func level_lead_ms(saved: Variant) -> int:
	if saved is bool:
		return LEVEL_LEAD_DEFAULT_MS if saved else -1
	if saved is int or saved is float:
		if float(saved) < 0.0:
			return -1
		var best := LEVEL_LEADS_MS[0]
		for s in LEVEL_LEADS_MS:
			if absf(s - float(saved)) < absf(best - float(saved)):
				best = s
		return best
	return LEVEL_LEAD_DEFAULT_MS


## The LEVEL DISPLAY row stepped by `dir` through OFF and the lead steps (wraps).
## Returns what to save: false for OFF, else the lead in ms.
static func level_step(saved: Variant, dir: int) -> Variant:
	var n := LEVEL_LEADS_MS.size() + 1 # OFF, then the steps
	var i := LEVEL_LEADS_MS.find(level_lead_ms(saved)) + 1 # OFF (-1) -> 0
	i = posmod(i + dir, n)
	return false if i == 0 else LEVEL_LEADS_MS[i - 1]

static var _active: int = -1


## True on a phone, or with `-- --mobile` on the desktop.
static func active() -> bool:
	if _active < 0:
		_active = 1 if OS.has_feature("mobile") or OS.get_cmdline_user_args().has("--mobile") else 0
	return _active == 1


## True only on a real phone (not the desktop simulation): sensors, the safe
## area and app focus come from the device.
static func device() -> bool:
	return OS.has_feature("mobile")


## The height the phone's sizes are measured on: the window height for a
## window of 16:9 or wider (exactly, so ordinary phones are unchanged), else
## the height of a 16:9 window of the same width. An unfolded foldable (about
## 1.1:1) or a tablet thus gets the text, buttons and side view of a 16:9 phone
## as wide as it, and its extra height shows more rows and more of the world.
## Continuous in the shape; a window taller than wide follows the same rule.
static func layout_height(size: Vector2) -> float:
	return minf(size.y, size.x * LAYOUT_ASPECT_H / LAYOUT_ASPECT_W)


## The phone layout height of the window `node` is shown in (the root
## viewport; the game does not stretch).
static func window_layout_height(node: Node) -> float:
	return layout_height(node.get_tree().root.get_visible_rect().size)


## Layout height over window height: 1 on the desktop, the web and phones of
## 16:9 or wider; below 1 on a window narrower than 16:9 on the phone. Sizes
## given as a share of the screen's rows are multiplied by it.
static func layout_share(node: Node) -> float:
	if not active() or node == null or not node.is_inside_tree():
		return 1.0
	var size := node.get_tree().root.get_visible_rect().size
	return layout_height(size) / size.y if size.y > 0.0 else 1.0


## How much a camera widens its view on the phone so a window narrower than
## 16:9 sees as far to the sides as 16:9 does (the vertical view grows
## instead of the horizontal one shrinking): 1 / layout_share(), so exactly 1
## off the phone and at 16:9 or wider.
static func view_widen(node: Node) -> float:
	var s := layout_share(node)
	return 1.0 / s if s > 0.0 and s < 1.0 else 1.0


## A vertical field of view (degrees) widened by `k` (view_widen()).
static func widen_fov(fov_deg: float, k: float) -> float:
	if k == 1.0:
		return fov_deg
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(fov_deg) * 0.5) * k))


## The phone's glyph size: the layout height over `rows`, within the
## renderer's 6..64 px.
static func glyph_px(layout_h: float, rows: int) -> int:
	return clampi(roundi(layout_h / float(maxi(rows, 1))), 6, 64)


## Text and control scale from the layout height (a phone's reported display
## scale is not reliable).
static func ui_scale(layout_h: float) -> float:
	return maxf(layout_h / UI_REF_HEIGHT, 1.0)


## The part of the viewport clear of notches and rounded corners, in viewport
## pixels. On the desktop simulation: the whole viewport, less the insets of
## the test flag `-- --safearea=<left>,<top>,<right>,<bottom>` (pixels).
static func safe_rect(vp: Viewport) -> Rect2:
	var full := vp.get_visible_rect()
	if not device():
		var inset := test_safe_insets()
		if inset == Vector4.ZERO:
			return full
		return full.grow_individual(-inset.x, -inset.y, -inset.z, -inset.w)
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var win := Vector2(DisplayServer.window_get_size())
	if win.x <= 0.0 or win.y <= 0.0:
		return full
	# Screen pixels to viewport pixels (the window fills the screen on a phone).
	var k := full.size / win
	var r := Rect2((safe.position - Vector2(DisplayServer.window_get_position())) * k, safe.size * k)
	return r.intersection(full) if r.has_area() else full


static var _test_insets: Variant = null


## `-- --safearea=l,t,r,b`: simulated safe-area insets in pixels for the
## desktop simulation (left, top, right, bottom); zero without the flag.
static func test_safe_insets() -> Vector4:
	if _test_insets == null:
		_test_insets = Vector4.ZERO
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--safearea="):
				var p := arg.trim_prefix("--safearea=").split(",")
				if p.size() == 4:
					_test_insets = Vector4(p[0].to_float(), p[1].to_float(), p[2].to_float(), p[3].to_float())
	return _test_insets
