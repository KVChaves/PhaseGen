class_name UIEffects
extends RefCounted

## Shared hover/selection visual effect for all image-based TextureButtons.
## Mirrors the brightness model used by the main menu cursor:
##   resting  — slightly dimmed (NORMAL_MODULATE)
##   hovered  — full brightness (HOVER_MODULATE)
##   disabled — heavily dimmed (DISABLED_MODULATE)

const NORMAL_MODULATE   = Color(0.75, 0.75, 0.75, 1.0)
const HOVER_MODULATE    = Color(1.00, 1.00, 1.00, 1.0)
const DISABLED_MODULATE = Color(0.40, 0.40, 0.40, 1.0)
const TWEEN_DURATION    = 0.15


static func apply_btn_hover(btn: Control) -> void:
	btn.modulate = NORMAL_MODULATE

	btn.mouse_entered.connect(func():
		if not is_instance_valid(btn): return
		var base := btn as BaseButton
		if base != null and base.disabled: return
		var t := btn.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		t.tween_property(btn, "modulate", HOVER_MODULATE, TWEEN_DURATION)
	)

	btn.mouse_exited.connect(func():
		if not is_instance_valid(btn): return
		var base         := btn as BaseButton
		var is_disabled  := base != null and base.disabled
		var target       := DISABLED_MODULATE if is_disabled else NORMAL_MODULATE
		var t := btn.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		t.tween_property(btn, "modulate", target, TWEEN_DURATION)
	)
