extends RefCounted
## Stable kind indices are shared by the layout, mesh factory and inspector.
enum { BED, SOFA, TABLE, LOCKER, SHELF, PRESS, BENCH, RACK, PALLET, SEATS, TICKETS,
	KIOSK, PUMP, TANK, PIPE_BANK, TRANSFORMER, BOARD, SPOOL, RUBBLE, PAPER, SCRAP, CARTONS }
# Clearance envelopes in metres, including attached controls and pipework.
const SIZES := [
	Vector3(1.22,1.02,2.25),Vector3(1.02,1.05,2.35),Vector3(1.65,1.02,1.82),
	Vector3(.72,2.12,1.32),Vector3(.55,1.92,1.56),Vector3(2.32,3.45,3.18),
	Vector3(1.02,1.61,2.45),Vector3(1.35,3.14,3.34),Vector3(1.42,1.18,1.68),
	Vector3(.86,1.14,2.54),Vector3(1.02,2.32,1.65),Vector3(1.66,2.69,3.2),
	Vector3(2.12,2.38,3.48),Vector3(1.92,3.18,1.92),Vector3(.96,2.95,3.48),
	Vector3(2.3,3.24,3.42),Vector3(1.14,2.44,2.28),Vector3(1.32,1.2,1.25),
	Vector3(1.14,.31,1.18),Vector3(.83,.05,1.05),Vector3(1.04,.32,1.44),Vector3(.96,.45,.91)
]
const IDS := ["furniture.bed","furniture.sofa","furniture.table","furniture.locker","furniture.shelf","furniture.press","furniture.bench","furniture.rack","furniture.pallet","furniture.seats","furniture.tickets","furniture.kiosk","furniture.pump","furniture.tank","furniture.pipe_bank","furniture.transformer","furniture.board","furniture.spool","furniture.rubble","furniture.paper","furniture.scrap","furniture.cartons"]
const NAMES := ["床","沙發","桌子","置物櫃","層架","沖壓機","工作檯","重型貨架","棧板","候車座椅","售票機","販賣亭","泵浦","儲槽","管排","變壓器","配電盤","電纜捲盤","碎石堆","散落紙張","廢金屬","紙箱"]
const SOURCE := "scripts/world/view/furnishing_mesh.gd"
const TINT := ["ffffff","e3e7e4","d5d9db","f4e0cb"]
