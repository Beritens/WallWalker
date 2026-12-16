class_name Boxer
extends Node2D


@export var direction:= 1.0
@export var mainBody: MoveAlongClosestPath

@export var targetL: Node2D

@export var targetR: Node2D

func _ready() -> void:
	mainBody.direction = direction
	mainBody.scale.x = direction
	
	targetL.scale.x = direction
	targetR.scale.x = direction
