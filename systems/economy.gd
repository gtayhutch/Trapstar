extends Node
## Autoload "Economy". Cash on hand and bank balance, in whole dollars.
## Tunables live in res://data/config/economy_config.tres.

signal cash_changed(new_amount: int, delta: int, reason: String)
signal bank_changed(new_amount: int, delta: int, reason: String)

const CONFIG_PATH := "res://data/config/economy_config.tres"

var config: EconomyConfig
var cash: int = 0
var bank: int = 0
## Running totals for the current day, reset on GameClock.day_started.
## Useful for an end of day summary.
var earned_today: int = 0
var spent_today: int = 0


func _ready() -> void:
	config = load(CONFIG_PATH) as EconomyConfig
	if config == null:
		push_warning("Economy: %s missing, using defaults" % CONFIG_PATH)
		config = EconomyConfig.new()
	reset_to_defaults()
	SaveManager.register("economy", self)
	GameClock.day_started.connect(_on_day_started)


func can_afford(amount: int) -> bool:
	return amount >= 0 and amount <= cash


## Adds cash. Returns the amount actually added (may be less if cash_cap is set).
func add_cash(amount: int, reason: String = "") -> int:
	if amount <= 0:
		return 0
	var room := amount if config.cash_cap <= 0 else maxi(config.cash_cap - cash, 0)
	var added := mini(amount, room)
	if added > 0:
		cash += added
		earned_today += added
		cash_changed.emit(cash, added, reason)
	return added


## Takes cash if the player has enough. Returns false and changes nothing otherwise.
func spend_cash(amount: int, reason: String = "") -> bool:
	if amount < 0 or not can_afford(amount):
		return false
	if amount == 0:
		return true
	cash -= amount
	spent_today += amount
	cash_changed.emit(cash, -amount, reason)
	return true


func deposit(amount: int) -> bool:
	if amount <= 0 or amount > cash:
		return false
	cash -= amount
	bank += amount
	cash_changed.emit(cash, -amount, "deposit")
	bank_changed.emit(bank, amount, "deposit")
	return true


func withdraw(amount: int) -> bool:
	if amount <= 0 or amount > bank:
		return false
	if config.cash_cap > 0 and cash + amount > config.cash_cap:
		return false
	bank -= amount
	cash += amount
	bank_changed.emit(bank, -amount, "withdraw")
	cash_changed.emit(cash, amount, "withdraw")
	return true


func _on_day_started(_day: int) -> void:
	earned_today = 0
	spent_today = 0


# --- Save ---

func reset_to_defaults() -> void:
	cash = config.starting_cash
	bank = config.starting_bank
	earned_today = 0
	spent_today = 0
	cash_changed.emit(cash, 0, "reset")
	bank_changed.emit(bank, 0, "reset")


func get_save_data() -> Dictionary:
	return {"cash": cash, "bank": bank, "earned_today": earned_today, "spent_today": spent_today}


func load_save_data(data: Dictionary) -> void:
	cash = maxi(int(data.get("cash", config.starting_cash)), 0)
	bank = maxi(int(data.get("bank", config.starting_bank)), 0)
	earned_today = int(data.get("earned_today", 0))
	spent_today = int(data.get("spent_today", 0))
	cash_changed.emit(cash, 0, "load")
	bank_changed.emit(bank, 0, "load")
