extends RefCounted
## Beatable bots (from Tennis Brothers logic/bot_brain.gd, QA1-09). Each incoming ball gets a
## difficulty 0..1 (pace, width, depth, spin); the level turns it into MISS / WEAK / NORMAL.
## Tune levels by MEASURED win share of simulated players (see testing reference), e.g.
## friendly: a kid with ±150 ms timing and 10 % whiffs wins ~45 % of points.
## Also require the bot to physically reach its stand point (≤ 0.5 m) at contact.

enum Outcome { MISS, WEAK, NORMAL }

const HALF_LENGTH := 11.885
const LEVELS := {
	"friendly": { "miss_base": 0.04, "miss_per_difficulty": 0.2, "weak": 0.3, "run": 6.0 },
	"normal": { "miss_base": 0.02, "miss_per_difficulty": 0.1, "weak": 0.15, "run": 6.5 },
	"hard": { "miss_base": 0.01, "miss_per_difficulty": 0.05, "weak": 0.05, "run": 7.0 },
	"wall": { "miss_base": 0.0, "miss_per_difficulty": 0.0, "weak": 0.0, "run": 7.0 },   ## tests / ball machine
}


static func level(id: String) -> Dictionary:
	return LEVELS.get(id, LEVELS["friendly"])


## flight_time: hitter → bounce (s); contact: where the bot must hit; home: its home spot;
## spin: true for topspin/slice.
static func difficulty(flight_time: float, contact: Vector3, home: Vector3, spin: bool) -> float:
	var pace := clampf((1.35 - flight_time) / 0.6, 0.0, 1.0)
	var wide := clampf((absf(contact.x - home.x) - 1.0) / 2.5, 0.0, 1.0)
	var deep := clampf((absf(contact.z) - (HALF_LENGTH - 0.5)) / 2.0, 0.0, 1.0)
	return clampf(0.45 * pace + 0.3 * wide + 0.15 * deep + (0.25 if spin else 0.0), 0.0, 1.0)


static func miss_chance(lv: Dictionary, diff: float) -> float:
	return clampf(float(lv.miss_base) + float(lv.miss_per_difficulty) * diff, 0.0, 0.95)


## MISS: make no plan (call the miss at contact time; still play a swing at air).
## WEAK: soft central return (power ~0.15, flat or lob). NORMAL: random lane/power/shot mix.
static func decide(lv: Dictionary, diff: float, rng: RandomNumberGenerator) -> Outcome:
	var r := rng.randf()
	var m := miss_chance(lv, diff)
	if r < m:
		return Outcome.MISS
	if r < m + float(lv.weak):
		return Outcome.WEAK
	return Outcome.NORMAL
