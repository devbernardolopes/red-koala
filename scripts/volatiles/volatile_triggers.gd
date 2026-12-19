class_name VolatileTriggers
extends RefCounted

## Trigger names volatiles react to ([VolatileInteraction.trigger]).
## Triggers are plain StringNames so effects, elements and liquids can
## all author them against the same vocabulary.

const WATER: StringName = &"water"
const COLD: StringName = &"cold"


## The trigger an element's effects fire: the element's own id, so the
## cold resistance gives &"cold". A null element triggers nothing.
static func for_element(element: ResistanceData) -> StringName:
	return element.id if element else &""
