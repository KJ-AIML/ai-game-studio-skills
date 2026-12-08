extends RefCounted
## Damped spring (iOS-style "response" + "damping fraction"), analytic, so a Tween can drive it
## deterministically (pause-proof, testable). From PolyDock core/ui_kit/motion.
## No class_name: `const Spring := preload("spring.gd")`.
## Defaults: response 0.45 s / damping 0.8 for everything that moves, 0.4 / 0.62 for releases/pops.
##   progress(t) : 0 → 1 (with overshoot when damping < 1) for a unit step
##   settle_time(): when |x − 1| and the velocity are under 0.1 %
##   rubber(x)   : iOS rubber band beyond [lo, hi]
##
## Drive any property with it:
##   var dur := Spring.settle_time()
##   node.create_tween().tween_method(func(t): node.scale = from.lerp(to, Spring.progress(t)), 0.0, dur, dur)
const RESPONSE := 0.45
const DAMPING := 0.8
const BOUNCE_RESPONSE := 0.4
const BOUNCE_DAMPING := 0.62


## Position of a unit step at time t (s). v0 = initial velocity in units/s.
static func progress(t: float, response: float = RESPONSE, damping: float = DAMPING, v0: float = 0.0) -> float:
	if t <= 0.0:
		return 0.0
	var w := TAU / maxf(response, 0.001)
	var z := clampf(damping, 0.01, 1.0)
	var x0 := -1.0  # displacement from the target
	if z < 0.999:
		var wd := w * sqrt(1.0 - z * z)
		var a := x0
		var b := (v0 + z * w * x0) / wd
		return 1.0 + exp(-z * w * t) * (a * cos(wd * t) + b * sin(wd * t))
	# critically damped
	return 1.0 + exp(-w * t) * (x0 + (v0 + w * x0) * t)


## Time until the step stays within `eps` of the target.
static func settle_time(response: float = RESPONSE, damping: float = DAMPING, eps: float = 0.001) -> float:
	var w := TAU / maxf(response, 0.001)
	var z := clampf(damping, 0.01, 1.0)
	return log(1.0 / eps) / (z * w)


## Largest overshoot past 1.0 for a unit step (0 when critically damped).
static func overshoot(response: float = RESPONSE, damping: float = DAMPING) -> float:
	var best := 0.0
	var t := 0.0
	var end := settle_time(response, damping)
	while t < end:
		best = maxf(best, progress(t, response, damping) - 1.0)
		t += 1.0 / 240.0
	return best


## iOS rubber band: free inside [lo, hi], resistance grows outside (d = reach).
static func rubber(x: float, lo: float, hi: float, d: float = 120.0) -> float:
	if x < lo:
		var e := lo - x
		return lo - (1.0 - 1.0 / (e * 0.55 / d + 1.0)) * d
	if x > hi:
		var e := x - hi
		return hi + (1.0 - 1.0 / (e * 0.55 / d + 1.0)) * d
	return x
