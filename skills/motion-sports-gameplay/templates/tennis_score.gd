extends RefCounted
## Tennis scoring for two teams (0 = near, 1 = far): 0/15/30/40, deuce, advantage, games,
## sets (short sets for kids by default), serve alternation and doubles server rotation.
## From Tennis Brothers logic/match_score.gd. Pure state; unit-test every transition.

const NAMES := ["0", "15", "30", "40"]

var games_per_set := 2              ## kids: first to 2 games
var sets_to_win := 1                ## 1 = one set, 2 = best of three
var set_win_by_two := false         ## true = real tennis (6-4); no tie-break here
var first_serving_team := 1         ## far serves first, so humans (near) receive first

var points := [0, 0]
var games := [0, 0]
var sets := [0, 0]
var set_history: Array = []         ## finished sets as [games_near, games_far]
var serving_team := 1
var serve_turns := [0, 0]           ## games each team has served (doubles rotation)
var winner := -1


func reset() -> void:
	points = [0, 0]
	games = [0, 0]
	sets = [0, 0]
	set_history = []
	serving_team = first_serving_team
	serve_turns = [0, 0]
	winner = -1


func is_over() -> bool:
	return winner >= 0


## Awards a point; returns what it completed: { game, set, match }.
func point_won(team: int) -> Dictionary:
	var out := { "game": false, "set": false, "match": false }
	if winner >= 0 or team < 0 or team > 1:
		return out
	var o := 1 - team
	points[team] += 1
	if points[team] < 4 or points[team] - points[o] < 2:
		return out
	out.game = true
	points = [0, 0]
	games[team] += 1
	serve_turns[serving_team] += 1
	serving_team = 1 - serving_team
	if games[team] < games_per_set or (set_win_by_two and games[team] - games[o] < 2):
		return out
	out.set = true
	set_history.append(games.duplicate())
	games = [0, 0]
	sets[team] += 1
	if sets[team] >= sets_to_win:
		out.match = true
		winner = team
	return out


func is_deuce() -> bool:
	return points[0] >= 3 and points[0] == points[1]


func advantage() -> int:
	if points[0] >= 3 and points[1] >= 3 and points[0] != points[1]:
		return 0 if points[0] > points[1] else 1
	return -1


func point_text(team: int) -> String:
	return "AD" if advantage() == team else NAMES[mini(points[team], 3)]


## Winner first on result screens (QA1-23); `first` = team to list first.
func final_line(first: int = 0) -> String:
	var parts: PackedStringArray = []
	for g in set_history:
		parts.append("%d-%d" % [g[first], g[1 - first]])
	return " ".join(parts) if not parts.is_empty() else "%d-%d" % [games[first], games[1 - first]]


## Which of the serving team's slots serves this game (alternates each time the team serves).
func server_slot(team_slots: Array) -> int:
	return 0 if team_slots.is_empty() else team_slots[serve_turns[serving_team] % team_slots.size()]


## Deuce court (server's right) on even point totals.
func deuce_court() -> bool:
	return (points[0] + points[1]) % 2 == 0
