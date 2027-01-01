extends RefCounted
## One look for every screen outside the fight: type, colour, spacing and control states.

# Loaded when first needed, not preloaded: an autoload reaches this script before a fresh
# copy has imported the fonts. Held on to, or text drawn by hand loses its glyphs.
static var _fonts := {}
static var BODY: Font:
	get: return _font("Barlow-Medium")
static var DISPLAY: Font:
	get: return _font("BarlowCondensed-Bold")
static var LABEL: Font:
	get: return _font("BarlowCondensed-SemiBold")

static func _font(file: String) -> Font:
	if not _fonts.has(file):
		_fonts[file] = load("res://assets/fonts/%s.ttf" % file)
	return _fonts[file]

const GROUND := Color("080c11")
const SURFACE := Color("131b25")
const RAISED := Color("1d2835")
const LINE := Color("2f3d4d")
const TEXT := Color("eef2f6")
const MUTED := Color("9fafc0")
const ACCENT := Color("ffa126")
const ON_ACCENT := Color("140e06")

static var _theme: Theme

static func box(fill: Color, border := Color.TRANSPARENT, width := 0, pad := 18.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(4)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s

static func _buttons(t: Theme, type: String, fill: Color, hover: Color, border: Color, ink: Color) -> void:
	t.set_stylebox("normal", type, box(fill, border, 1))
	t.set_stylebox("hover", type, box(hover, ACCENT, 1))
	t.set_stylebox("pressed", type, box(hover.darkened(0.25), ACCENT, 1))
	t.set_stylebox("hover_pressed", type, box(hover, ACCENT, 1))
	t.set_stylebox("disabled", type, box(Color(SURFACE, 0.5), Color(LINE, 0.5), 1))
	var ring := box(Color.TRANSPARENT, TEXT, 2)
	ring.set_expand_margin_all(3)
	t.set_stylebox("focus", type, ring)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, type, ink)
	t.set_color("font_disabled_color", type, Color(MUTED, 0.65))
	t.set_font("font", type, LABEL)
	t.set_font_size("font_size", type, 26)

static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = BODY
	t.default_font_size = 20
	t.set_color("font_color", "Label", TEXT)
	_buttons(t, "Button", SURFACE, RAISED, LINE, TEXT)
	for type in ["Primary", "Quiet"]:
		t.set_type_variation(type, "Button")
	_buttons(t, "Primary", ACCENT, Color("ffb552"), ACCENT, ON_ACCENT)
	_buttons(t, "Quiet", Color.TRANSPARENT, SURFACE, Color.TRANSPARENT, MUTED)
	t.set_color("font_hover_color", "Quiet", TEXT)
	t.set_color("font_focus_color", "Quiet", TEXT)
	_buttons(t, "OptionButton", SURFACE, RAISED, LINE, TEXT)
	t.set_stylebox("panel", "PopupMenu", box(RAISED, LINE, 1, 8))
	t.set_stylebox("hover", "PopupMenu", box(SURFACE.lightened(0.15)))
	t.set_font_size("font_size", "PopupMenu", 22)
	t.set_constant("v_separation", "PopupMenu", 12)
	t.set_stylebox("normal", "LineEdit", box(GROUND, LINE, 1, 14))
	t.set_stylebox("focus", "LineEdit", box(Color.TRANSPARENT, ACCENT, 2, 14))
	t.set_color("caret_color", "LineEdit", ACCENT)
	t.set_color("selection_color", "LineEdit", Color(ACCENT, 0.35))
	t.set_color("font_placeholder_color", "LineEdit", MUTED.darkened(0.1))
	var track := box(RAISED, Color.TRANSPARENT, 0, 0)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var filled := track.duplicate()
	filled.bg_color = ACCENT
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", filled)
	t.set_stylebox("grabber_area_highlight", "HSlider", filled)
	# A slider picked with the d-pad or arrow keys shows it like a button does.
	var ring := box(Color.TRANSPARENT, TEXT, 2, 0)
	ring.set_expand_margin_all(6)
	t.set_stylebox("focus", "HSlider", ring)
	_theme = t
	return t

static func text(words: String, size := 20, color := TEXT, font: Font = null) -> Label:
	var l := Label.new()
	l.text = words
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if font != null:
		l.add_theme_font_override("font", font)
	return l
