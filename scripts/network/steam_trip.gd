extends Node

signal ready_to_play(peer: MultiplayerPeer, driver: bool)
signal problem(text: String)
signal invited(id: int)

const APP_ID := 480
const PROTOCOL := "roadward-trip-v1"
var api: Object
var initialized := false
var lobby := 0
var creating := false
var expected := 0

func initialize() -> bool:
	if initialized: return true
	if not Engine.has_singleton("Steam") or not ClassDB.class_exists("SteamMultiplayerPeer"):
		return false
	api = Engine.get_singleton("Steam")
	var result: Dictionary = api.steamInitEx(APP_ID, false)
	if result.get("status", -1) != 0: return false
	initialized = true
	api.lobby_created.connect(_created)
	api.lobby_joined.connect(_joined)
	api.join_requested.connect(func(id: int, _friend: int): invited.emit(id))
	api.initRelayNetworkAccess()
	return true

func _process(_delta: float) -> void:
	if initialized: api.run_callbacks()

func create_trip() -> void:
	if not initialize():
		problem.emit("Откройте Steam, войдите в аккаунт и попробуйте снова.")
		return
	creating = true
	api.createLobby(1, 4) # Friends-only lobby.

func join_trip(id: int) -> void:
	if id <= 0 or not initialize():
		problem.emit("Проверьте номер лобби и вход в Steam.")
		return
	expected = id
	api.joinLobby(id)

func _created(result: int, id: int) -> void:
	if not creating:
		if result == 1: api.leaveLobby(id)
		return
	creating = false
	if result != 1:
		problem.emit("Steam не смог создать лобби.")
		return
	lobby = id
	if not api.setLobbyData(id, "roadward", PROTOCOL):
		problem.emit("Не удалось настроить лобби.")
		return
	_attach(true)

func _joined(id: int, _permissions: int, _locked: bool, result: int) -> void:
	if creating or lobby == id: return
	if expected != id:
		if result == 1: api.leaveLobby(id)
		return
	expected = 0
	if result != 1:
		problem.emit("Лобби закрыто, заполнено или недоступно.")
		return
	lobby = id
	if api.getLobbyData(id,"roadward") != PROTOCOL:
		problem.emit("Лобби относится к другой игре или версии Roadward.")
		return
	_attach(false)

func _attach(driver: bool) -> void:
	var peer: MultiplayerPeer = ClassDB.instantiate("SteamMultiplayerPeer")
	var err: int = peer.host_with_lobby(lobby) if driver else peer.connect_to_lobby(lobby)
	if err != OK:
		problem.emit("Не удалось открыть транспорт Steam.")
		return
	ready_to_play.emit(peer, driver)

func invite_friends() -> void:
	if lobby: api.activateGameOverlayInviteDialog(lobby)

func leave() -> void:
	creating = false
	expected = 0
	if lobby and initialized: api.leaveLobby(lobby)
	lobby = 0

func _exit_tree() -> void:
	leave()
