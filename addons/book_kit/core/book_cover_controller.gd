class_name BookCoverController
extends Node
## Drives BookInstance.open_amount from a single continuous drag, mirroring
## BookPageTurnController's begin/pose/end pattern exactly (same progress
## formula, same commit/cancel snap-on-release behavior) so opening the
## cover feels like the same kind of interaction as turning a page -- it's
## just rigid (no bend solver) since a cover doesn't flex like paper.

signal opened
signal closed

const COMMIT_THRESHOLD := 0.5
const SNAP_DURATION := 0.25

var book: BookInstance

var _dragging: bool = false
var _last_progress: float = 0.0
var _tween: Tween


func setup(p_book: BookInstance) -> void:
	book = p_book


func begin_drag() -> void:
	if _tween:
		_tween.kill()
	_dragging = true


## target_book_local: a point in BookInstance's local space (wherever the
## opening hand/cursor currently is).
func pose_from_target(target_book_local: Vector3) -> void:
	if not book or not _dragging:
		return
	_last_progress = clampf(0.5 - target_book_local.x / (2.0 * book.pool.page_width), 0.0, 1.0)
	book.open_amount = _last_progress


func end_drag() -> void:
	if not _dragging:
		return
	_dragging = false
	var target := 1.0 if _last_progress > COMMIT_THRESHOLD else 0.0

	_tween = create_tween()
	_tween.tween_property(book, "open_amount", target, SNAP_DURATION)
	_tween.finished.connect(func() -> void:
		if target > 0.5:
			opened.emit()
		else:
			closed.emit()
	)
