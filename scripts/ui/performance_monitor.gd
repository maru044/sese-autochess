extends CanvasLayer

const UPDATE_USEC := 250_000
const PEAK_WINDOW_SECONDS := 5.0

@onready var _button: Button = %PerformanceButton
@onready var _panel: PanelContainer = %MonitorPanel
@onready var _fps: Label = %Fps
@onready var _frame: Label = %Frame
@onready var _peak: Label = %Peak
@onready var _gpu: Label = %Gpu
@onready var _render_cpu: Label = %RenderCpu
@onready var _draw_calls: Label = %DrawCalls

var _last_frame_usec := 0
var _sample_usec := 0
var _frame_count := 0
var _sample_peak_ms := 0.0
var _recent_peaks: Array[Vector2] = []


func _ready() -> void:
	_button.hide()
	_button.toggled.connect(_set_open)
	_set_open(false)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and KEY_F3 in [event.keycode, event.physical_keycode]:
		_button.button_pressed = not _button.button_pressed
		get_viewport().set_input_as_handled()


func _set_open(open: bool) -> void:
	_panel.visible = open
	set_process(open)
	if not open:
		return
	_last_frame_usec = 0
	_sample_usec = 0
	_frame_count = 0
	_sample_peak_ms = 0.0
	_recent_peaks.clear()
	_fps.text = "— FPS"
	for label in [_frame, _peak, _gpu, _render_cpu, _draw_calls]:
		label.text = "—"


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _last_frame_usec == 0:
		_last_frame_usec = now
		_sample_usec = now
		return
	var frame_ms := (now - _last_frame_usec) / 1000.0
	_last_frame_usec = now
	_frame_count += 1
	_sample_peak_ms = maxf(_sample_peak_ms, frame_ms)
	var elapsed := now - _sample_usec
	if elapsed < UPDATE_USEC:
		return

	var now_seconds := now / 1_000_000.0
	_recent_peaks.append(Vector2(now_seconds, _sample_peak_ms))
	var cutoff := now_seconds - PEAK_WINDOW_SECONDS
	while _recent_peaks[0].x < cutoff:
		_recent_peaks.pop_front()
	var peak_ms := 0.0
	for sample in _recent_peaks:
		peak_ms = maxf(peak_ms, sample.y)

	_fps.text = "%.0f FPS" % (_frame_count * 1_000_000.0 / elapsed)
	_frame.text = _milliseconds(elapsed / (1000.0 * _frame_count))
	_peak.text = _milliseconds(peak_ms)
	var viewport_rid := get_viewport().get_viewport_rid()
	_gpu.text = _milliseconds(RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid))
	_render_cpu.text = _milliseconds(RenderingServer.viewport_get_measured_render_time_cpu(viewport_rid))
	_draw_calls.text = str(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	_sample_usec = now
	_frame_count = 0
	_sample_peak_ms = 0.0


func _milliseconds(value: float) -> String:
	return "%.1f ms" % value if value > 0.0 else "—"
