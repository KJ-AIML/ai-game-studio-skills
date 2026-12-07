extends Node
## Network robustness harness over loopback (Godot 4.x). Generalised from PolyDock
## app/debug/qa2/net_stress.gd (scenarios C1-C10, I1). Runs scripted scenarios in one process:
## a host and N simulated clients that are polled every frame, plus LossyProxy, a UDP relay that
## injects packet loss and jitter (works for any UDP protocol, ENet included).
##   godot --headless --path <proj> res://debug/qa2/net_stress.tscn -- [--only=S1,S5]
## Prints "NET <id> PASS|FAIL|INFO <measurement>" lines and a summary.
##
## Replace _make_host/_make_client with your real session classes (PolyDock used CoreSessionHost /
## CoreSessionClient with HELLO/WELCOME/REJECT) so the scenarios exercise YOUR protocol: slot
## assignment, rejects, device-id takeover, auto-reconnect. The ENet versions below are only a
## runnable baseline. Simulate failures the way they happen on phones:
##   - graceful close  = client.close()                  (app exits normally)
##   - silent drop     = stop polling the client         (Wi-Fi gone, app frozen/killed, no FIN)
##   - host silent     = stop polling the host           (tablet backgrounded / frozen)
##   - app restart     = silent drop + new client with the SAME device id
##   - flaky Wi-Fi     = route through LossyProxy(loss, jitter)
## Record measured times, not just pass/fail: "host noticed silent drop after 9.1 s" is the
## finding that drove PolyDock ADR 0011 (timeouts 3-5 s, auto-reconnect).

const BASE_PORT := 47950
const MAX_CLIENTS := 4

var _args := {}
var _hosts: Array = []       ## polled every frame unless removed (= host silent)
var _clients: Array = []     ## SimClient, polled unless .polling = false (= silent drop)
var _proxies: Array = []
var _results: Array = []


class SimClient:
	var peer := ENetMultiplayerPeer.new()
	var polling := true
	var connected_at := -1
	var disconnects := 0

	func _init() -> void:
		peer.peer_connected.connect(func(_id: int) -> void: connected_at = Time.get_ticks_msec())
		peer.peer_disconnected.connect(func(_id: int) -> void: disconnects += 1)

	func connect_to(port: int) -> void:
		peer.create_client("127.0.0.1", port)

	func tick() -> void:
		if polling and peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
			peer.poll()

	func is_connected_ok() -> bool:
		return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## Lossy/jittery UDP relay: client -> listen port -> (drop/delay) -> host port, and back.
class LossyProxy:
	var listen := PacketPeerUDP.new()
	var up := PacketPeerUDP.new()
	var loss := 0.0
	var jitter_min := 0
	var jitter_max := 0
	var client_addr := ""
	var client_port := 0
	var q_up: Array = []      ## [deliver_ms, bytes]
	var q_down: Array = []
	var rng := RandomNumberGenerator.new()
	var dropped := 0
	var passed := 0
	var blackout_until := 0   ## drop everything until this tick (router reboot / walking out of range)

	func _init(p_listen: int, p_host: int, p_loss: float, jmin: int, jmax: int) -> void:
		listen.bind(p_listen, "127.0.0.1")
		up.bind(0, "127.0.0.1")
		up.set_dest_address("127.0.0.1", p_host)
		loss = p_loss
		jitter_min = jmin
		jitter_max = jmax
		rng.seed = 11

	func tick(now: int) -> void:
		while listen.get_available_packet_count() > 0:
			var b := listen.get_packet()
			client_addr = listen.get_packet_ip()
			client_port = listen.get_packet_port()
			_enqueue(q_up, b, now)
		while up.get_available_packet_count() > 0:
			_enqueue(q_down, up.get_packet(), now)
		_flush(q_up, now, true)
		_flush(q_down, now, false)

	func _enqueue(q: Array, b: PackedByteArray, now: int) -> void:
		if now < blackout_until or rng.randf() < loss:
			dropped += 1
			return
		passed += 1
		# independent per-packet jitter also REORDERS packets; unreliable-sequenced channels then
		# drop the late ones, so measured sensor loss > injected loss (PolyDock C6: 10 % → 45 %)
		q.append([now + rng.randi_range(jitter_min, jitter_max), b])

	func _flush(q: Array, now: int, upstream: bool) -> void:
		var keep: Array = []
		for e in q:
			if e[0] <= now:
				if upstream:
					up.put_packet(e[1])
				elif client_addr != "":
					listen.set_dest_address(client_addr, client_port)
					listen.put_packet(e[1])
			else:
				keep.append(e)
		q.assign(keep)

	func close() -> void:
		listen.close()
		up.close()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else ""
	await get_tree().process_frame
	var all := ["S1", "S2", "S3", "S4", "S5"]
	var only: Array = String(_args.get("only", "")).split(",", false) if _args.has("only") else all
	for id in all:
		if only.has(id):
			print("\n===== NET scenario %s =====" % id)
			await call("_" + id.to_lower())
			_cleanup()
	print("\n===== NET SUMMARY =====")
	for r in _results:
		print(r)
	get_tree().quit()


func _process(_d: float) -> void:
	var now := Time.get_ticks_msec()
	for p in _proxies:
		p.tick(now)
	for h in _hosts:
		h.poll()
	for c in _clients:
		c.tick()


# ------------------------------------------------------------------ helpers

func _r(id: String, ok: bool, msg: String) -> void:
	var line := "NET %s %s %s" % [id, "PASS" if ok else "FAIL", msg]
	print(line)
	_results.append(line)


func _info(id: String, msg: String) -> void:
	var line := "NET %s INFO %s" % [id, msg]
	print(line)
	_results.append(line)


## Wait until `until` returns true; returns elapsed ms or -1 on timeout. Always measure, never sleep-and-hope.
func _wait(until: Callable, max_ms: int) -> int:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < max_ms:
		if until.call():
			return Time.get_ticks_msec() - t0
		await get_tree().process_frame
	return -1


func _sleep(ms: int) -> void:
	await _wait(func() -> bool: return false, ms)


func _make_host(port: int) -> ENetMultiplayerPeer:
	var h := ENetMultiplayerPeer.new()
	h.set_bind_ip("127.0.0.1")
	var err := h.create_server(port, MAX_CLIENTS)
	if err != OK:
		push_error("host start %d failed %d" % [port, err])
	_hosts.append(h)
	return h


func _make_client() -> SimClient:
	var c := SimClient.new()
	_clients.append(c)
	return c


func _peer_count(h: ENetMultiplayerPeer) -> int:
	return h.host.get_peers().filter(func(p: ENetPacketPeer) -> bool:
		return p.get_state() == ENetPacketPeer.STATE_CONNECTED).size()


func _cleanup() -> void:
	for c in _clients:
		c.peer.close()
	_clients.clear()
	for h in _hosts:
		h.close()
	_hosts.clear()
	for x in _proxies:
		x.close()
	_proxies.clear()


# ------------------------------------------------------------------ scenarios

## Capacity: MAX_CLIENTS join, one more is refused, the room keeps MAX_CLIENTS.
func _s1() -> void:
	var h := _make_host(BASE_PORT)
	for i in MAX_CLIENTS:
		_make_client().connect_to(BASE_PORT)
	var ms := await _wait(func() -> bool: return _peer_count(h) == MAX_CLIENTS, 3000)
	_r("S1a", ms >= 0, "%d clients joined in %d ms" % [MAX_CLIENTS, ms])
	var extra := _make_client()
	extra.connect_to(BASE_PORT)
	await _sleep(1500)
	_r("S1b", _peer_count(h) == MAX_CLIENTS and not extra.is_connected_ok(), "extra client refused, host count %d" % _peer_count(h))


## Leave detection: graceful close vs silent drop (the silent one is what phones do).
func _s2() -> void:
	var h := _make_host(BASE_PORT + 1)
	var left: Array = []
	h.peer_disconnected.connect(func(_id: int) -> void: left.append(Time.get_ticks_msec()))
	var a := _make_client()
	var b := _make_client()
	a.connect_to(BASE_PORT + 1)
	b.connect_to(BASE_PORT + 1)
	await _wait(func() -> bool: return _peer_count(h) == 2, 3000)
	a.peer.close()
	var ms := await _wait(func() -> bool: return left.size() == 1, 5000)
	_r("S2a", ms >= 0 and ms < 1000, "graceful close noticed in %d ms" % ms)
	b.polling = false
	ms = await _wait(func() -> bool: return left.size() == 2, 45000)
	_info("S2b", "silent drop noticed after %d ms (-1 = not within 45 s); target for LAN party games ≈ 3-5 s" % ms)


## Host silent: how long until a client notices (it must then auto-reconnect, not strand the player).
func _s3() -> void:
	var h := _make_host(BASE_PORT + 2)
	var c := _make_client()
	c.connect_to(BASE_PORT + 2)
	await _wait(func() -> bool: return c.is_connected_ok(), 3000)
	_hosts.erase(h)                       # host stops servicing
	var ms := await _wait(func() -> bool: return c.disconnects > 0 or c.peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED, 45000)
	_info("S3", "host silent → client noticed after %d ms" % ms)
	h.close()


## Churn: connect/close loops, including aborts before the handshake completes (half-open peers
## held host slots for ~31 s in PolyDock QA2-02), then a real client must still join at once.
## Verified with this raw-ENet baseline (Godot 4.7.2, max 4 clients): FAILS, the real client cannot
## join within 40 s. Fix pattern (ADR 0011): more transport slots than players (32), reap peers that
## do not identify (HELLO) within ~5 s, map device id → slot at the session layer.
## (Baseline S2b on the same run: silent drop noticed after ~9.5 s with ENet default timeouts.)
func _s4() -> void:
	var h := _make_host(BASE_PORT + 3)
	for i in 10:
		var c := _make_client()
		c.connect_to(BASE_PORT + 3)
		await get_tree().process_frame
		c.polling = false                 # abort mid-handshake, no disconnect sent
	var real := _make_client()
	real.connect_to(BASE_PORT + 3)
	var ms := await _wait(func() -> bool: return real.is_connected_ok(), 40000)
	_r("S4", ms >= 0 and ms < 2000, "join after 10 aborted handshakes took %d ms" % ms)


## Loss + jitter through the proxy: join time and survival at 10/30/50 % loss.
func _s5() -> void:
	var cases := [[0.1, 20, 80], [0.3, 30, 150], [0.5, 50, 250]]
	for i in cases.size():
		var cs: Array = cases[i]
		var hp := BASE_PORT + 10 + i * 2
		var h := _make_host(hp)
		var px := LossyProxy.new(hp + 1, hp, cs[0], cs[1], cs[2])
		_proxies.append(px)
		var c := _make_client()
		c.connect_to(hp + 1)
		var ms := await _wait(func() -> bool: return c.is_connected_ok(), 30000)
		await _sleep(3000)
		_info("S5.%d" % i, "loss %.0f%% jitter %d-%d ms: join %d ms, still connected after 3 s: %s, proxy dropped %d passed %d" % [
			cs[0] * 100.0, cs[1], cs[2], ms, c.is_connected_ok(), px.dropped, px.passed])
		_hosts.erase(h)
		h.close()
