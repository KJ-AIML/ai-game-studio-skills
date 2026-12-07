extends RefCounted
## Maps a controller's u32 millisecond clock onto the host clock (from PolyDock
## app/core/motion/core_clock_mapper.gd). One instance per player; reset on reconnect.
##
## offset = min(arrival_host − ts_controller) over a sliding window: the least-delayed packet
## best approximates the true offset + minimum one-way latency, so Wi-Fi jitter does not move
## swing timestamps (RTT/2 does). 64-bit storage: a Vector2i (32-bit) overflowed on real clocks.
##
##   mapper.observe(pkt.timestamp_ms, Time.get_ticks_msec())   # every packet
##   var host_ms := mapper.to_host(pkt.timestamp_ms)

const WINDOW_MS := 3000

var _arrivals := PackedInt64Array()
var _offsets := PackedInt64Array()
var _last_ts := -1
var _unwrapped_base := 0


func observe(controller_ts: int, arrival_host_ms: int) -> void:
	var ts := _unwrap(controller_ts)
	_arrivals.append(arrival_host_ms)
	_offsets.append(arrival_host_ms - ts)
	while _arrivals.size() > 1 and arrival_host_ms - _arrivals[0] > WINDOW_MS:
		_arrivals.remove_at(0)
		_offsets.remove_at(0)


func has_estimate() -> bool:
	return not _offsets.is_empty()


func offset_ms() -> int:
	if _offsets.is_empty():
		return 0
	var best := _offsets[0]
	for o in _offsets:
		best = mini(best, o)
	return best


func to_host(controller_ts: int) -> int:
	return _unwrap_peek(controller_ts) + offset_ms()


func reset() -> void:
	_arrivals.clear()
	_offsets.clear()
	_last_ts = -1
	_unwrapped_base = 0


## u32 timestamps wrap every ~49.7 days; keep a monotonic 64-bit view.
func _unwrap(ts: int) -> int:
	ts &= 0xFFFFFFFF
	if _last_ts >= 0 and ts < _last_ts and _last_ts - ts > 0x80000000:
		_unwrapped_base += 0x100000000
	_last_ts = ts
	return _unwrapped_base + ts


## Same as _unwrap without changing state (to_host may be called for any recent ts).
func _unwrap_peek(ts: int) -> int:
	ts &= 0xFFFFFFFF
	if _last_ts >= 0 and ts < _last_ts and _last_ts - ts > 0x80000000:
		return _unwrapped_base + 0x100000000 + ts
	return _unwrapped_base + ts
