class_name ScrollBlankingEffect
extends Resource

## Per-round chance for one scroll stack exposed to a volatile to
## turn into blank paper (see [VolatileSystem] item effects). Authored
## on the volatile's data, not in code (Steam carries 0.05).
@export_range(0.01, 1.0, 0.01) var chance: float = 0.05
