extends Node

var selected_game: String = ""#chess checkers
var selected_mode: String = "" 
var selected_connection: String = ""
var selected_difficulty: String = ""
var selected_color: String = ""
var selected_time: String = ""
var selected_variant: String = "" #english  russian #competitive classec
var selected_checkers_variant: String = ""#giveaway  classic 
var selected_checkers_first_move: String = ""#random  nope host client

# Пользовательские шахматные часы.
var custom_time_minutes: int = 10
var custom_time_increment_seconds: int = 0

var save_position: bool = false
