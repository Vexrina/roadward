extends SceneTree

class TestJourney extends "res://scripts/journey/journey.gd":
	func save_game(_path: String = PERSIST_PATH, _background := false) -> bool:
		return true

# Optional live test, requires a signed-in Steam client.
func _init() -> void:
	call_deferred("_test")

func _test() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.journey = TestJourney.new()
	root.add_child(game)
	game._steam_start(true,0)
	var deadline := Time.get_ticks_msec()+20000
	while game.joining and Time.get_ticks_msec()<deadline:
		await process_frame
	var passed:bool = game.host_active and game.steam_trip.lobby != 0 and game.multiplayer.multiplayer_peer != null
	if passed:
		var lobby:int = game.steam_trip.lobby
		passed = game.steam_trip.api.getLobbyData(lobby,"roadward") == game.steam_trip.PROTOCOL and game.steam_trip.api.getLobbyMemberLimit(lobby) == 4
	print("Steam live lobby, metadata, transport and four seats: ",passed," ",game.feedback)
	game.disconnect_game("")
	passed = passed and game.steam_trip.lobby == 0
	game.free()
	quit(0 if passed else 1)
