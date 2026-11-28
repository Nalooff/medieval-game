class_name HealthComponent
extends Node
## Points de vie réutilisables (joueur, PNJ, ennemis).

signal damaged(amount: float, source: Node)
signal healed(amount: float)
signal died(source: Node)

@export var max_health := 100.0
@export var invulnerable := false
## Si vrai, l'armure équipée (Inventory.defense) réduit les dégâts reçus (joueur uniquement).
@export var use_armor := false

var current := 100.0
var is_dead := false


func _ready() -> void:
	current = max_health


## Si défini (PNJ « marionnette » côté client en ligne), les dégâts sont envoyés à l'hôte au lieu d'être appliqués.
var net_proxy: Callable = Callable()


func take_damage(amount: float, source: Node = null) -> float:
	if net_proxy.is_valid():
		net_proxy.call(amount, source)
		return 0.0
	if is_dead or invulnerable or amount <= 0.0:
		return 0.0
	var dmg := amount
	if use_armor:
		dmg *= 1.0 - clampf(Inventory.defense() * 0.05, 0.0, 0.7)
	current = maxf(0.0, current - dmg)
	damaged.emit(dmg, source)
	if current <= 0.0:
		is_dead = true
		died.emit(source)
	return dmg


func heal(amount: float) -> void:
	if is_dead:
		return
	current = minf(max_health, current + amount)
	healed.emit(amount)


func revive(fraction: float = 1.0) -> void:
	is_dead = false
	current = max_health * clampf(fraction, 0.05, 1.0)


func fraction() -> float:
	return current / max_health if max_health > 0.0 else 0.0
