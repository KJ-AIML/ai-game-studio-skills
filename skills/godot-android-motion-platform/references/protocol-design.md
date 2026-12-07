# LAN protocol + ENet session design for phone controllers

Worked example: PolyDock protocol v1 (`docs/architecture/network-protocol.md`,
`app/core/network/*.gd`, tests in `app/tests/core/network/`). All numbers little-endian.

## 1. Ports and channels

| Use | Port | Transport |
| --- | --- | --- |
| Discovery beacon | UDP 47000 | `PacketPeerUDP` broadcast every 500 ms |
| Session | UDP 47001 | `ENetConnection` (not `ENetMultiplayerPeer`/RPC: raw packets, own codecs) |

ENet channels: **0 = reliable** (control, heartbeat, buttons, haptics), **1 = unreliable sequenced**
(sensor stream; ENet drops late/out-of-order packets for you). First draft had ENet + a raw UDP
sensor socket; one port with two channels removed a second connect/disconnect path with no LAN
latency difference (ADR 0002). Keep a `seq` in the sensor packet anyway: it measures loss.

## 2. Discovery beacon

```
APPNAME|<protocol_version>|<room_name>|<session_port>|<players>/<max>      (UTF-8)
```

- Host sends to `255.255.255.255` **and** each private IPv4's `/24` directed broadcast
  (`192.168.1.255`): some Android Wi-Fi stacks drop the limited broadcast. Private = `10.*`,
  `192.168.*`, `172.16–31.*`.
- Receiver binds `*:47000` (needs the MulticastLock on Android), uses the **UDP source IP** as host
  address, drops incompatible versions, expires rooms after 2 s of silence, emits `rooms_changed`
  only on real changes.
- Sanitize the room name (`|` → space, max 32 chars, default name if empty). Reject non-int ports and
  ports outside 1–65535. The parser must survive garbage (fuzz it).
- Fallbacks: manual IP entry and a QR code `ip:port`. Routers with client isolation block both
  broadcast and ENet; tell the user on screen.

## 3. Message table (first byte = type)

| type | name | dir | ch | layout |
| --- | --- | --- | --- | --- |
| 0x01 | SENSOR | C→H | 1 | 54 B, below |
| 0x02 | HAPTIC | H→C | 0 | `player u8, pattern u8, intensity u8 (0–255), duration_ms u16` (6 B) |
| 0x10 | HELLO | C→H | 0 | `version u8, handedness u8, color u32 RGBA8, id_len u8, device_id[id_len], name utf8…` |
| 0x11 | WELCOME | H→C | 0 | `player_id u8` |
| 0x12 | REJECT | H→C | 0 | `reason u8` (1 full, 2 version, 3 bad hello, 4 REPLACED), then disconnect_later |
| 0x20/0x21 | PING/PONG | both | 0 | `t_ms u32` sender clock, echoed unchanged → RTT = (now − t) & 0xFFFFFFFF |
| 0x30 | BUTTON | C→H | 0 | `button u8, pressed u8` (edges, reliable) |
| 0x31 | PROFILE | C→H | 0 | HELLO layout (rename / handedness change) |

Unknown REJECT reasons are a plain reject on old clients: new reasons don't need a version bump.

### SENSOR, 54 bytes

| off | size | field |
| --- | --- | --- |
| 0 | 1 | type 0x01 |
| 1 | 4 | `seq` u32 (wraps; receiver drops stale/duplicate, wrap-aware) |
| 5 | 4 | `timestamp_ms` u32, phone clock |
| 9 | 1 | `player_id` u8 (host ignores it and uses the session's id) |
| 10 | 16 | `quat` f32 x,y,z,w (recentered on the phone in the sandbox; host can recenter too) |
| 26 | 12 | `lin_accel` f32 m/s² |
| 38 | 12 | `gyro` f32 rad/s |
| 50 | 2 | `buttons` u16 bitmask (bit = PadButton; MODIFIER held during a swing) |
| 52 | 2 | `stick` i8 x,y |

Design notes:
- Exact sizes: decoders return null on `size != SIZE` or wrong type, and on non-finite floats.
- First estimate was "~40 B"; write the table before the code and count.
- Shrink later if needed: quaternion as i16×4 saves 8 B. At 100 Hz × 4 phones it doesn't matter on LAN.
- Send raw peaks, not interpretations: detection runs on the host so thresholds are tuned in one place.

Seq tracker (`CoreSeqTracker`): `delta = (seq − last) & 0xFFFFFFFF`; `0` or `≥ 2^31` = stale;
`lost += delta − 1`; rate over a 1 s window of arrivals; **windowed loss** from recent gaps (cumulative
loss hides recovery; it's what the debug overlay should show).

## 4. Clock mapping (host side, per player)

`offset = min(arrival_host_ms − unwrap(ts_phone))` over a sliding 3 s window; `host_time =
unwrap(ts) + offset`. The least-delayed packet approximates true offset + minimum one-way latency,
so Wi-Fi jitter never shifts swing timestamps. RTT/2 assumes symmetric paths and jitters. Store in
`PackedInt64Array` (a `Vector2i` overflowed on real clocks). Unwrap u32 with a monotonic base.
Template: `motion-sports-gameplay/templates/clock_mapper.gd`.

## 5. Handshake and slot assignment

1. Controller hears beacon → Join (or IP / QR).
2. `ENetConnection.create_host(1, 2)` + `connect_to_host(ip, port, 2)`.
3. On `EVENT_CONNECT` (both sides): `configure_peer(peer)` = `throttle_configure(1000, 32, 0)` +
   `set_timeout(32, 3000, 5000)`. Client sends HELLO.
4. Host: bad HELLO → REJECT 3; version mismatch → REJECT 2; device_id holds a live slot → takeover;
   else pick a slot → WELCOME(id) and `player_joined`; none free → REJECT 1.
5. Both sides PING every 500 ms (reliable): RTT for display and it doubles as keep-alive.

Slot picking (`_pick_slot`): the device's remembered slot if free; else the lowest slot **not
remembered by another device**; else the lowest free slot. Remember ≤ 1 device per slot (table
stays bounded; QA2-07 found it growing to 35 entries after 30 devices).

Platform assigns the slot color (`PDPlayer.slot_color(id)`), not the phone: P1 red `#E5503C`,
P2 blue `#3F7FD0`, P3 yellow `#EBB33E`, P4 green `#5FAF4A`.

## 6. Failure modes found by QA2 and the fixes (all measured on loopback stress)

| ID | Symptom | Cause | Fix | After |
| --- | --- | --- | --- | --- |
| throttle | 11.8 % sensor loss on Wi-Fi | ENet adaptive throttle drops *unreliable* packets when RTT fluctuates | `throttle_configure(1000, 32, 0)` after connect | 0.0 % windowed loss, 100 Hz |
| QA2-02 | nobody can join for ~31 s after 5 quick Join/Back | aborted connects hold ENet peer slots ~30 s (`MAX_PLAYERS + 2 = 6` slots) | 32 peer slots + reap peers without HELLO after 5 s (`peer_disconnect_now`) | 31.6 s → ~20 ms |
| QA2-03 | relaunched app gets a new slot, or "ROOM FULL" for 6–10 s | slot picker ignored that the same device_id still held a (ghost) slot | takeover + REJECT REPLACED to the old peer | same slot, ~20 ms, 0 rejects |
| QA2-04 | 6–9 s to notice a drop; no auto-reconnect; kid must tap Join | ENet default timeouts; client returned to the room list | timeouts 3–5 s + client auto-reconnect | detect 3.2–5.2 s; 4 phones back in their slots after a blackout |
| QA2-07 | stale RTT/seq after `stop()`; slot table grows forever | tables not cleared | clear all in `stop()`; one device per slot | all empty |
| QA2-08 | join takes 4 s at 30 % loss, 18.7 s at 50 %; reliable RTT 1.3 s | retransmits | accepted; show "weak signal" | — |

Why not timeouts of 2–3 s: tried; a ≥ 3 s Wi-Fi or GC stall disconnected every phone, and 50 % loss
made links flap.

## 7. Takeover (same device_id, old peer still "live")

```gdscript
func _take_over(id, peer, prof):
    var old: ENetPacketPeer = _peer_of[id]
    _id_of_peer.erase(old)            # its later EVENT_DISCONNECT is ignored: no player_left
    if old.is_active():
        _reject(old, REPLACED)        # a still-alive old app learns it lost, does NOT reconnect
    _apply_profile(_players[id], prof)
    _bind(id, peer, prof.device_id)   # new seq tracker, RTT cleared, WELCOME(id)
    player_changed.emit(_players[id]) # same PDPlayer object, no leave/join
```

Trust model: on a home LAN the host trusts `device_id`; spoofing it steals a slot. Acceptable for a
living-room game; write it down in the ADR.

## 8. Client state machine with auto-reconnect

```text
IDLE ─connect_to→ CONNECTING ─EVENT_CONNECT→ WAITING_WELCOME ─WELCOME→ JOINED
                     │ timeout 4 s / disconnect (first join)  → IDLE + disconnected
JOINED ─unexpected drop→ RECONNECTING (connection_lost) ─attempt→ CONNECTING … ─WELCOME→ JOINED (reconnected)
RECONNECTING: retry now, then 250/500/1000/2000 ms (then 2 s) × U(0.75, 1.25); 4 s per attempt
              REJECT ROOM_FULL → keep trying · any other REJECT → IDLE + rejected (no retry)
              window 60 s exceeded → IDLE + disconnected
close() = deliberate leave from any state: no signals, no retry
reconnect_now(): JOINED → drop link silently (no disconnect packet) and retry at once
```

Rules that kept it correct (each has a loopback test):
- **State is final before any signal**; a handler may call `close()` or `connect_to()`. Bump
  `_gen` in both; after `emit`, `if gen != _gen: return`.
- The first join never auto-reconnects (`disconnected` immediately).
- 4 s per attempt is long enough to get through ~50 % loss (ENet resends CONNECT at ~0.5/1.5/3.5 s)
  so retries don't litter the host with half-open peers.
- Jitter ±25 % so four phones don't retry in lockstep after a router reboot.
- `send_sensor()` is a no-op unless JOINED; `send_button()` returns `bool` so the UI can say
  "reconnecting…" instead of swallowing presses. Presses already in a link that dies are lost
  (accepted, documented).
- Resume after pause ≥ 1 s (wall clock, `Time.get_unix_time_from_system()`; ticks don't advance in
  deep sleep) → `reconnect_now()`: if the host still holds the old peer, the new HELLO takes over
  (no bot flicker in the game); if it already dropped it, the remembered slot is free.

## 9. Host poll loop

```gdscript
func poll(now_ms := Time.get_ticks_msec()):
    while true:
        var ev := _enet.service(0)
        match ev[0]:
            EVENT_NONE, EVENT_ERROR: break
            EVENT_CONNECT:    CoreProtocol.configure_peer(ev[1]); _pending[ev[1]] = now_ms
            EVENT_DISCONNECT: _pending.erase(ev[1]); _drop_peer(ev[1])
            EVENT_RECEIVE:    _on_receive(ev[1], ev[1].get_packet(), now_ms)
    _reap_pending(now_ms)            # no HELLO within 5 s → peer_disconnect_now()
    if now_ms - _last_ping_ms >= 500: ping every bound peer (reliable)
```

Everything takes `now_ms` so tests drive time. The host never blocks; one `poll()` per frame.

## 10. Game-facing behavior

- `player_left` → the game keeps the slot and lets a bot play it until the phone is back
  (`_pd_player_changed(player)` with `connected=false/true`). A phone that drops mid-toss: the
  stand-in serves immediately instead of waiting.
- Consider pausing the match when **no** human is connected (router reboot: kids came back to a
  changed score; QA2-10, design decision).
- Show signal quality to adults (RTT, windowed loss) somewhere unobtrusive.

## 11. Tests worth copying (`app/tests/core/network/`)

`test_packets` (round-trip + malformed), `test_beacon` (parse/sanitize), `test_seq_tracker` (wrap,
stale, windowed loss), `test_session_loopback` (real ENet over 127.0.0.1: join, sensor id override,
buttons, haptics, ping), `test_session_reconnect` (takeover, full-room relaunch, aborted connects,
HELLO reaping, silent phone detected within timeout, auto-reconnect to same slot, `reconnect_now`,
host restart, window give-up, never-joined, `stop()` clears and table bounded, `close()` inside
`connection_lost`/`reconnecting`, ROOM_FULL keeps retrying, other rejects end, live duplicate not
ping-ponging). The QA stress harness (`debug/qa2/net_stress.tscn -- --only=C4 --aborts=5`) is
throwaway but its scenario list (C2 silent drops, C3 relaunch, C4 aborts, C6 50 % loss + jitter,
C8 stop/restart, C9 ghost in full room, C10 4-phone blackout) is the acceptance set.
