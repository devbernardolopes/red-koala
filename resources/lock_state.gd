class_name LockState
extends RefCounted

signal locked_changed(locked: bool)

var _locked: bool = true
var locked: bool:
	get:
		return _locked
	set(value):
		if _locked == value:
			return
		_locked = value
		locked_changed.emit(value)
var attempts: int = 0
var trapped_armed: bool = true
