class_name SignInfoBuilder
extends RefCounted

## Builds the read panel for one [Sign]: the same [HudInfoPanel] data shape
## as [ItemInfoBuilder] and [ObjectInfoBuilder], with the sign's authored
## message as a single full-width (span) row under a Message heading. Only
## readers who pass [method Sign.can_read] ever reach this builder through
## the UI; the object Info panel ([ObjectInfoBuilder]) never shows the text.


## The read data for [param sign].
static func build(sign: Sign) -> Dictionary:
	if not is_instance_valid(sign):
		return {"title": "", "visual": null, "sections": []}
	return {
		"title": sign.get_display_name(),
		"visual": null,
		"sections": [{
			"title": "Message",
			"rows": [{"label": "", "value": sign.message, "span": true}],
		}],
	}
