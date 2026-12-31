extends Resource
## An immutable description shared by every instance of this roadside stop.
## Progress belongs to the individual address in journey.events_done.

@export var title := ""
@export var hint := ""
@export var action := ""
@export var reply := ""
@export var item := ""
@export var coins := 0
@export var regions := PackedInt32Array()
@export var opens := 0
@export var closes := 24
@export_range(0.0,1.0) var rain_limit := 1.0

func available(trip) -> bool:
	return trip.hour>=opens and trip.hour<closes and (rain_limit>=1.0 or trip.local_conditions().precipitation<=rain_limit)
