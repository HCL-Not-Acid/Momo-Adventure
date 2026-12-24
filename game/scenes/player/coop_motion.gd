extends RefCounted

# 仅限制向外的水平分量，最后 32 像素逐渐减速。
# 最大间距比单屏宽度少 112 像素（左右各留 56 像素安全边），保证两人始终能同时完整留在画面内。
const COOP_EDGE_MARGIN := 56.0

static func limit_x(actor: Node2D, partner: Node2D, speed: float, delta: float) -> float:
	if not is_instance_valid(partner) or is_zero_approx(speed):
		return speed
	var gap := (actor.global_position.x - partner.global_position.x) * signf(speed)
	if gap <= 0.0:
		return speed
	var camera := actor.get_viewport().get_camera_2d()
	var width := actor.get_viewport_rect().size.x / (camera.zoom.x if camera else 1.0)
	var room := maxf(160.0, width - COOP_EDGE_MARGIN * 2.0) - gap
	if room <= 0.0:
		return 0.0
	var eased := absf(speed) * sqrt(minf(room / 32.0, 1.0))
	return signf(speed) * minf(eased, room / delta)
