extends SceneTree
## Run from project root: godot --headless -s res://scripts/tools/test_centaur_boarding.gd
func _initialize():run.call_deferred()
func run():
	var lab=load("res://scenes/tools/centaur_rider_lab.tscn").instantiate()
	root.add_child(lab);lab.set_process(false);lab.still=false
	var r=lab.rider
	if not r:quit(1);return
	var states=[];var landed=[]
	r.boarding_changed.connect(func(v):states.append(v))
	r.grounded_at.connect(func(x):landed.append(x))
	lab._play(2);lab._board_input(false)
	var prev:Vector3=r.skeleton.to_global(r.skeleton.get_bone_global_pose(r.pelvis_index).origin)
	var max_step:=0.
	for k in 660:
		if k==192:lab._play(2) # Ground/boarding cannot start the horse.
		if k==242:lab._board_input(true)
		lab._advance(1./120.)
		var h:Vector3=r.skeleton.to_global(r.skeleton.get_bone_global_pose(r.pelvis_index).origin)
		max_step=maxf(max_step,h.distance_to(prev));prev=h
	var ok:bool=states==[1,2,3,0] and landed.size()==1 and r.stage==0 and lab.active_mode==0 and max_step<.04
	lab._play(3);lab._board_input(false)
	ok=ok and lab.jumping and r.stage==0
	print("BOARDING_TEST ",("PASS" if ok else "FAIL")," stages=",states," handoffs=",landed.size()," max pelvis step m=",max_step)
	quit(0 if ok else 12)
