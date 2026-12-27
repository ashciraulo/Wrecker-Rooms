shader_type spatial;
// The house surface shader: nearest-filtered low-res textures, optional triplanar mapping,
// and per-object tint (optionally masked by the texture's alpha). Vertex snapping (wobble) was
// removed: it made surfaces cut into each other.
// The takeover ages every surface. At 0 the texture is calmed down to clean, simple colour. By
// about .35 it is the plain texture. Past that dirt, rust, cracks and blood build up in fine detail.
render_mode diffuse_lambert, specular_schlick_ggx, cull_back;

global uniform float takeover;
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable, hint_default_white;
uniform sampler2D grime_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
// How strongly the takeover marks this surface. 0 for lamps, screens and signs.
uniform float wear = 0.0;
// Texture alpha says where the tint applies (1 = tinted, 0 = raw texture: rust, chips, bare metal).
uniform bool tint_mask = false;
// Triplanar mapping in object space (or world space), uv_scale = texture repeats per metre.
uniform bool triplanar = true;
uniform bool world_space = false;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.85;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.3;
uniform vec4 emission : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;
// Emission takes the texture's colour (lit signs, windows, screens).
uniform bool emission_textured = false;
// Above zero: cut out pixels whose alpha is below this (wheel faces, decals).
uniform float alpha_cut = 0.0;

varying vec3 tri_pos;
varying vec3 tri_weight;
varying vec3 tri_normal;
varying float world_y;

void vertex() {
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	if (world_space) {
		p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	}
	tri_pos = p;
	tri_normal = n;
	vec3 w = pow(abs(n), vec3(6.0));
	tri_weight = w / max(dot(w, vec3(1.0)), 0.0001);
}

vec4 sample_tex(vec2 uv, float calm) {
	vec4 t = texture(albedo_tex, uv * uv_scale + uv_offset);
	if (calm > 0.0) {
		t = mix(t, textureLod(albedo_tex, uv * uv_scale + uv_offset, 12.0), calm);
	}
	return t;
}

void fragment() {
	float calm = wear > 0.0 ? (1.0 - smoothstep(0.0, 0.34, takeover)) : 0.0;
	vec4 t;
	if (triplanar) {
		// Flip so text and stripes read the right way round on +X/+Z faces.
		t = sample_tex(vec2(-tri_pos.z, -tri_pos.y), calm * 0.68) * tri_weight.x
			+ sample_tex(tri_pos.xz, calm * 0.68) * tri_weight.y
			+ sample_tex(vec2(tri_pos.x, -tri_pos.y), calm * 0.68) * tri_weight.z;
	} else {
		t = sample_tex(UV, 0.0);
	}
	if (alpha_cut > 0.0 && t.a < alpha_cut) {
		discard;
	}
	if (triplanar && tint_mask) {
		// Clean paint has no chips.
		t.a = mix(t.a, 1.0, calm * 0.85);
		t.rgb = mix(t.rgb, vec3(max(t.r, max(t.g, t.b))), calm * 0.7);
	}
	vec3 tint = tint_mask ? mix(vec3(1.0), albedo.rgb, t.a) : albedo.rgb;
	vec3 col = t.rgb * tint * (1.0 + 0.1 * calm);
	float rough = roughness;
	float metal = metallic;
	float spec = specular;

	float age = smoothstep(0.16, 1.0, takeover) * wear;
	if (age > 0.0) {
		// Flattest axis only. The model faces are boxes, so the seams fall on their edges.
		vec2 g = tri_weight.x > 0.5 ? vec2(tri_pos.z, -tri_pos.y) : tri_weight.y > 0.5 ? tri_pos.xz : vec2(tri_pos.x, -tri_pos.y);
		float upright = 1.0 - abs(tri_normal.y);
		vec4 broad = texture(grime_tex, g * 0.17);
		vec4 mid = texture(grime_tex, g * 0.61 + 0.37);
		vec4 fine = texture(grime_tex, g * 2.3 + broad.r * 0.05);
		float low = 1.0 - smoothstep(0.0, 1.6, world_y);

		// Dirt first: soot in the low places, runs down the walls, cracks in the paint.
		float dirt = smoothstep(0.94 - 0.42 * age, 1.2 - 0.36 * age, broad.r * 0.55 + mid.r * 0.45 + 0.24 * low + 0.16 * fine.r);
		dirt = max(dirt, upright * smoothstep(0.98 - 0.5 * age, 1.1 - 0.3 * age, mid.g * 0.75 + fine.g * 0.3 + 0.1 * broad.r));
		vec3 soot = mix(vec3(0.075, 0.05, 0.035), vec3(0.035, 0.02, 0.017), fine.r);
		col = mix(col, col * 0.32 + soot * 0.6, dirt * min(1.0, age * 1.5) * 0.72);
		float crack = smoothstep(0.5, 0.95, max(mid.a, fine.a * 0.85)) * smoothstep(0.25, 0.7, age);
		col *= 1.0 - 0.72 * crack;
		// Then rust on metal and paint.
		float bare = max(metallic * 1.6, tint_mask ? 0.8 : 0.0);
		float rust = smoothstep(1.0 - 0.4 * age, 1.14 - 0.36 * age, mid.r * 0.6 + broad.g * 0.35 + fine.r * 0.2) * min(bare, 1.0);
		col = mix(col, mix(vec3(0.36, 0.12, 0.05), vec3(0.15, 0.045, 0.025), fine.r), rust * 0.85);
		// Blood last: spatter, long runs, then a creeping net of capillaries.
		float gore = smoothstep(0.4, 1.0, age);
		float spat = smoothstep(0.98 - 0.5 * gore, 1.05 - 0.44 * gore, max(mid.b, fine.b * 0.85) + 0.1 * broad.r) * step(0.01, gore);
		float runs = upright * smoothstep(1.06 - 0.36 * gore, 1.14 - 0.34 * gore, mid.g * 0.55 + broad.b * 0.32 + broad.r * 0.42) * step(0.01, gore);
		float pool = (1.0 - upright) * smoothstep(1.04 - 0.4 * gore, 1.09 - 0.39 * gore, broad.r * 0.75 + mid.r * 0.25 + 0.1 * broad.b) * step(0.01, gore);
		float blood = clamp(max(spat, max(runs, pool)), 0.0, 1.0);
		col = mix(col, mix(vec3(0.3, 0.014, 0.02), vec3(0.12, 0.004, 0.01), fine.r + 0.3 * pool), blood * 0.92);
		rough = mix(mix(rough, 0.95, max(dirt, rust) * 0.7), 0.16 + 0.25 * fine.r, blood);
		metal *= 1.0 - max(max(dirt, rust), blood) * 0.9;
		spec = mix(spec, 0.6, blood);

		float height = -0.6 * crack + 0.35 * blood + 0.25 * rust * fine.r + 0.18 * dirt * fine.r;
		vec3 dx = dFdx(VERTEX), dy = dFdy(VERTEX);
		vec3 r1 = cross(dy, NORMAL), r2 = cross(NORMAL, dx);
		float det = dot(dx, r1);
		vec3 grad = sign(det) * (dFdx(height) * r1 + dFdy(height) * r2);
		NORMAL = normalize(abs(det) * NORMAL - grad * 0.012 * age);
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	vec3 e = emission.rgb * emission_energy;
	if (emission_textured) {
		e *= t.rgb;
	}
	EMISSION = e;
}
