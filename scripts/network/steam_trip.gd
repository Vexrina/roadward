extends Node

signal ready_to_play(peer: MultiplayerPeer, driver: bool)
signal problem(text: String)
signal invited(id: int)

const Code := preload("res://scripts/network/session_code.gd")
var session_code := ""
var _lookup := ""
const PROTOCOL := preload("res://scripts/network/session_code.gd").PROTOCOL
var api: Object
var initialized := false
static var _api_ready := false
var lobby := 0
var creating := false
var expected := 0

func initialize() -> bool:
	if initialized: return true
	if not Engine.has_singleton("Steam") or not ClassDB.class_exists("SteamMultiplayerPeer"):
		return false
	api = Engine.get_singleton("Steam")
	var app_id := int(ProjectSettings.get_setting("roadward/steam/app_id",0))
	if app_id in [0,480]:
		if not OS.is_debug_build() and not OS.has_feature("closed_test"): return false
		app_id = 480
	# Steam is process-wide. Loading a new scene must not initialize it twice.
	if not _api_ready:
		var result: Dictionary = api.steamInitEx(app_id,false)
		if result.get("status", -1) != 0: return false
		_api_ready = true
	initialized = true
	api.lobby_created.connect(_created)
	api.lobby_joined.connect(_joined)
	api.lobby_match_list.connect(_matches)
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
	session_code = Code.generate()
	api.createLobby(2, 4)

func join_code(value: String) -> void:
	if not Code.valid(value) or not initialize():
		problem.emit("Проверьте код и вход в Steam.")
		return
	_lookup = value
	api.addRequestLobbyListStringFilter("roadward",PROTOCOL,0)
	api.addRequestLobbyListStringFilter("code",value,0)
	api.addRequestLobbyListDistanceFilter(3)
	api.requestLobbyList()

func _matches(ids: Array) -> void:
	if _lookup.is_empty(): return
	var code := _lookup
	_lookup = ""
	if ids.size()!=1 or api.getLobbyData(ids[0],"code")!=code:
		problem.emit("Код не найден или неоднозначен. Попросите приглашение.")
		return
	join_trip(ids[0])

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
	if not api.setLobbyData(id,"roadward",PROTOCOL) or not api.setLobbyData(id,"code",session_code):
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
	_lookup = ""
	session_code = ""
	creating = false
	expected = 0
	if lobby and initialized: api.leaveLobby(lobby)
	lobby = 0

func _exit_tree() -> void:
	leave()
