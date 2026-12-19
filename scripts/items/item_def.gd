extends Resource

@export var id: StringName
@export var label_key: String
@export var label: String
@export_enum("food","drink","ingredient","material","part","tool","keepsake","clothes","badge","music","container","furniture") var group: String
@export var mass_kg: float
@export var volume := Vector3i.ONE
@export var stack_max := 1
@export_enum("common","uncommon","rare","legendary") var rarity := "common"
@export var value := 1
@export var perishable: Dictionary
@export var temperature: Dictionary
@export var durability := 0
@export_enum("head","torso","legs","feet","hands","back","face","badge") var equip_slot := ""
@export var warmth := 0.0
@export var rain := 0.0
@export var wind := 0.0
@export var visibility := 0.0
@export var use: Dictionary
@export var scene: PackedScene
@export var tags: PackedStringArray

func title() -> String:
	var localized := tr(label_key)
	return label if localized == label_key else localized
