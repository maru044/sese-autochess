shader_type particles;
render_mode disable_force, disable_velocity;

void start() {
	if (RESTART_CUSTOM) {
		ACTIVE = false;
	}
}

void process() {
	// CUSTOM stores age, lifetime and initial grain size.
	CUSTOM.x += DELTA;
	VELOCITY.y -= 9.8 * DELTA;
	TRANSFORM[3].xyz += VELOCITY * DELTA;
	if (CUSTOM.x >= CUSTOM.y) {
		ACTIVE = false;
	} else {
		float size = CUSTOM.z * (1.0 - smoothstep(0.55, 1.0, CUSTOM.x / CUSTOM.y));
		TRANSFORM[0].xyz = vec3(size, 0.0, 0.0);
		TRANSFORM[1].xyz = vec3(0.0, size, 0.0);
		TRANSFORM[2].xyz = vec3(0.0, 0.0, size);
	}
}
