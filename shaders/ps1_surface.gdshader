shader_type spatial;
// The house surface shader: nearest-filtered low-res textures, optional triplanar mapping,
// per-object tint (optionally masked by the texture's alpha), and PS1-style vertex snapping.
// Snapping is driven by the global `ps1_snap` (grid lines per screen height, 0 = off), which the
// pause menu toggles.
render_mode diffuse_lambert, specular_schlick_ggx, cull_back;

global uniform float ps1_snap;

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable, hint_default_white;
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

void vertex() {
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	if (world_space) {
		p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	}
	tri_pos = p;
	vec3 w = pow(abs(n), vec3(6.0));
	tri_weight = w / max(dot(w, vec3(1.0)), 0.0001);
	// Once a shader writes POSITION it must write it on every path, or vertices land at the
	// origin (that broke the whole scene with wobble off). So always project, and snap only
	// when the wobble is on.
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	if (ps1_snap > 0.0 && clip.w > 0.0) {
		vec2 grid = vec2(ps1_snap * VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, ps1_snap) * 0.5;
		clip.xy = round(clip.xy / clip.w * grid) / grid * clip.w;
	}
	POSITION = clip;
}

vec4 sample_tex(vec2 uv) {
	return texture(albedo_tex, uv * uv_scale + uv_offset);
}

void fragment() {
	vec4 t;
	if (triplanar) {
		// Flip so text and stripes read the right way round on +X/+Z faces.
		t = sample_tex(vec2(-tri_pos.z, -tri_pos.y)) * tri_weight.x
			+ sample_tex(tri_pos.xz) * tri_weight.y
			+ sample_tex(vec2(tri_pos.x, -tri_pos.y)) * tri_weight.z;
	} else {
		t = sample_tex(UV);
	}
	if (alpha_cut > 0.0 && t.a < alpha_cut) {
		discard;
	}
	vec3 tint = tint_mask ? mix(vec3(1.0), albedo.rgb, t.a) : albedo.rgb;
	ALBEDO = t.rgb * tint;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	SPECULAR = specular;
	vec3 e = emission.rgb * emission_energy;
	if (emission_textured) {
		e *= t.rgb;
	}
	EMISSION = e;
}
