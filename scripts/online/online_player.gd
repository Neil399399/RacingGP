class_name OnlinePlayer
extends RefCounted
## 連線房間裡的一位玩家。每個欄位都由那位玩家自己的電腦決定，主機只負責轉給大家。

var id := 0                ## 網路上的編號；主機是 1
var name := ""             ## 玩家填的名稱；空的時候顯示「玩家 n」
var seat := 1              ## 房間裡第幾位（1 起算）
var car: CarDefinition
var tyre: TyreCompound
var drivetrain: CarSetup.Drivetrain = CarSetup.Drivetrain.RWD
var ready := false
var racing := false        ## 正在載入或比賽，還沒回到房間


func display_name() -> String:
	return name if not name.is_empty() else I18n.f("PLAYER %d", seat)


func to_data() -> Array:
	return [id, name, seat, car.id, tyre.id, int(drivetrain), ready, racing]


## 從網路收到的資料；格式不對時回傳 null。
static func from_data(data: Variant) -> OnlinePlayer:
	const TYPES := [TYPE_INT, TYPE_STRING, TYPE_INT, TYPE_STRING, TYPE_STRING, TYPE_INT, TYPE_BOOL, TYPE_BOOL]
	if not data is Array or data.size() != TYPES.size():
		return null
	for i in TYPES.size():
		if typeof(data[i]) != TYPES[i]:
			return null
	var garage := GameState.get_garage()
	var p := OnlinePlayer.new()
	p.id = data[0]
	p.name = PlayerName.clean(data[1])
	p.seat = clampi(data[2], 1, Online.MAX_PLAYERS)
	p.car = garage.cars[0]
	for c in garage.cars:
		if c.id == data[3]:
			p.car = c
	p.tyre = garage.tyres[0]
	for t in garage.tyres:
		if t.id == data[4]:
			p.tyre = t
	p.drivetrain = CarSetup.Drivetrain.AWD if data[5] == CarSetup.Drivetrain.AWD else CarSetup.Drivetrain.RWD
	p.ready = data[6]
	p.racing = data[7]
	return p
