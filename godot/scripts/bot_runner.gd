class_name BotRunner
extends RefCounted
## The bot's thinking, on a thread of its own. It plays a private copy of the game some way ahead
## and queues up the buttons it pressed; the game takes one set a frame. The game is deterministic,
## so the copy and the game stay in step, and a long think never holds up a frame.

const AHEAD := 240               # how many frames of buttons to keep ready

var _sim: Sim
var _bot := Bot.new()
var _thread := Thread.new()
var _lock := Mutex.new()
var _queue: Array = []           # [left, right, jump, down, x after, y after]
var _stop := false


func _init(from: Sim) -> void:
	_sim = from.clone()
	_bot.stride = 3
	_thread.start(_run)


func _run() -> void:
	while not (_sim.p.dead or _sim.p.won):
		_lock.lock()
		var n := _queue.size()
		var stop := _stop
		_lock.unlock()
		if stop:
			return
		if n >= AHEAD:
			OS.delay_msec(4)
			continue
		var k := _bot.input(_sim)
		_sim.step(k[0], k[1], k[2], k[3])
		k.append(_sim.p.x)
		k.append(_sim.p.y)
		_lock.lock()
		_queue.append(k)
		_lock.unlock()


## the next frame's buttons, or null when the bot has not got that far yet
func take():
	_lock.lock()
	var k = _queue.pop_front() if not _queue.is_empty() else null
	_lock.unlock()
	return k


func stop() -> void:
	_lock.lock()
	_stop = true
	_lock.unlock()


func finished() -> bool:
	return not _thread.is_alive()


func join() -> void:
	stop()
	_thread.wait_to_finish()
