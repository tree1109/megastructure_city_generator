extends RefCounted
## Stable kind indices are shared by the layout, mesh factory and inspector.
enum { CAR, VAN, SHELTER, BENCH, VENDOR, BINS, PARCELS, HYDRANT, BARRIER }
const SIZES := [
	Vector3(4.66,1.63,2.04), Vector3(5.3,2.47,2.24),
	Vector3(4.6,2.93,1.92), Vector3(2.35,1.1,.84),
	Vector3(1.24,2.16,.96), Vector3(1.72,1.42,1.04),
	Vector3(1.42,.94,1.03), Vector3(.68,1.07,.53),
	Vector3(2.24,1.3,1.2)
]
const IDS := ["street.car","street.van","street.shelter","street.bench","street.vendor","street.bins","street.parcels","street.hydrant","street.barrier"]
const NAMES := ["轎車","廂型車","候車亭","長椅","自動販賣機","垃圾桶","包裹堆","消防栓","施工路障"]
const SOURCE := "scripts/world/view/street_props.gd"
const PAINT := ["937463","697f81","b7b4a6","9a5544","817846"]
