shader_type spatial;
render_mode blend_mix, depth_draw_opaque, depth_test_default, cull_back, diffuse_lambert, specular_schlick_ggx;


// Varyings
varying vec3 var_tangent_view_dir;
varying vec3 var_instance_pos;

uniform sampler2D lit_interior_1 : source_color, filter_linear_mipmap;
uniform float depth : hint_range(0.0, 1.0) = 0.60000002384186;
uniform sampler2D lit_interior_2 : source_color, filter_linear_mipmap;
uniform sampler2D dark_interior : source_color, filter_linear_mipmap;
uniform float percentage_lit : hint_range(0.0, 1.0) = 0.41999998688698;
uniform float manual_darkorLit : hint_range(0.0, 1.0) = 0.0;
uniform float manual_interiortype : hint_range(0.0, 1.0) = 0.0;
uniform bool hasRandomWindows = true;
uniform float percentage_variations : hint_range(0.0, 1.0) = 0.5;
uniform float light_intensity : hint_range(0.0, 3.0) = 1.0;
uniform float manual_curtain_type : hint_range(0.0, 3.0) = 0.0;
uniform sampler2D curtain_texture : source_color, hint_default_black, filter_linear_mipmap;
// Trapstar: glow of lit windows at night, set by DayNightCycle. 0 in daylight.
uniform float night_glow : hint_range(0.0, 4.0) = 0.0;



void vertex() {
	// Per-instance origin so windows in one MultiMesh still get different rooms.
	var_instance_pos = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
// Input:14
	vec3 n_out14p0 = VERTEX;


// Input:16
	// Trapstar: camera position in model space with a 3x3 inverse instead of inverting the
	// whole 4x4 MODELVIEW_MATRIX per vertex.
	vec3 n_out6p0 = inverse(mat3(MODEL_MATRIX)) * (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);


// VectorOp:7
	vec3 n_out7p0 = n_out14p0 - n_out6p0;


// Input:4
	vec3 n_out4p0 = TANGENT;


// DotProduct:10
	float n_out10p0 = dot(n_out7p0, n_out4p0);


// Input:3
	vec3 n_out3p0 = NORMAL;


// VectorOp:8
	vec3 n_out8p0 = cross(n_out4p0, n_out3p0);


// VectorFunc:9
	vec3 n_out9p0 = normalize(n_out8p0);


// DotProduct:11
	float n_out11p0 = dot(n_out7p0, n_out9p0);


// DotProduct:12
	float n_out12p0 = dot(n_out7p0, n_out3p0);


// VectorCompose:13
	vec3 n_out13p0 = vec3(n_out10p0, n_out11p0, n_out12p0);


// VaryingSetter:15
	var_tangent_view_dir = n_out13p0;


}

void fragment() {
// Input:3
	vec2 n_out3p0 = UV;


// VaryingGetter:2
	vec3 n_out2p0 = var_tangent_view_dir;


// Vector2Constant:7
	vec2 n_out7p0 = vec2(0.500000, 0.500000);


	vec4 n_out6p0;
// Texture2D:6
	n_out6p0 = texture(lit_interior_1, n_out7p0);


// VectorDecompose:8
	float n_out8p0 = n_out6p0.x;
	float n_out8p1 = n_out6p0.y;
	float n_out8p2 = n_out6p0.z;
	float n_out8p3 = n_out6p0.w;


// FloatParameter:4
	float n_out4p0 = depth;


	float n_out9p0;
// Expression:9
	n_out9p0 = 0.0;
	{
		n_out9p0 = (n_out8p3 >= 1.0) ? n_out4p0 : n_out8p3;
	}


	float n_out10p0;
// Expression:10
	n_out10p0 = 0.0;
	{
		n_out10p0 = 1.0 / (1.0 - n_out9p0) - 1.0;
	}


	vec2 n_out11p0;
// Expression:11
	n_out11p0 = vec2(0.0, 0.0);
	{
		vec3 pos = vec3(n_out3p0 * 2.0 - 1.0, -1.0);
		vec3 rd = n_out2p0;
		rd.z *= -n_out10p0;
		// Keep each component away from 0 so the slab test never divides by zero.
		rd = sign(rd + 1e-6) * max(abs(rd), vec3(1e-4));
		vec3 id = 1.0 / rd;
		vec3 k = abs(id) - pos * id;
		float k_min = min(min(k.x, k.y), k.z);
		pos += k_min * rd;
		float interp = pos.z * 0.5 + 0.5;
		float real_z = clamp(interp, 0.0, 1.0) / n_out10p0 + 1.0;
		interp = 1.0 - (1.0 / real_z);
		interp *= n_out10p0 + 1.0;
		n_out11p0 = pos.xy * mix(1.0, n_out9p0, interp) * 0.5 + 0.5;
	}


// Input:15
	vec3 n_out15p0 = var_instance_pos;


	float n_out17p0;
	float n_out17p1;
// Expression:17
	n_out17p0 = 0.0;
	n_out17p1 = 0.0;
	{
		float r = n_out15p0.x * 127.1 + n_out15p0.y * 311.7 + n_out15p0.z * 999.0;
		r = fract(sin(r) * 1100.0);
		n_out17p1 = r;
		n_out17p0 = floor(r * 4.0);
	}


// FloatParameter:21
	float n_out21p0 = percentage_lit;


// FloatParameter:30
	float n_out30p0 = manual_darkorLit;


// FloatParameter:24
	float n_out24p0 = manual_interiortype;


// BooleanParameter:25
	bool n_out25p0 = hasRandomWindows;


// FloatParameter:22
	float n_out22p0 = percentage_variations;


	float n_out29p0;
	float n_out29p1;
// Expression:29
	n_out29p0 = 0.0;
	n_out29p1 = 0.0;
	{
		float r_lit = n_out17p1;
		float r_var = fract(n_out17p1 * 3.7 + 0.3);
		
		n_out29p0 = ((n_out25p0 ? 1.0 : 0.0) > 0.5) ? step(1.0 - n_out21p0, r_lit) : n_out30p0;
		n_out29p1 = ((n_out25p0 ? 1.0 : 0.0) > 0.5) ? step(1.0 - n_out22p0, r_var) : n_out24p0;
	}


// FloatParameter:23
	float n_out23p0 = light_intensity;


	vec3 n_out34p0;
// Expression:34
	n_out34p0 = vec3(0.0, 0.0, 0.0);
	{
		// Trapstar: the room is picked per window (lit or dark, and which lit room), so
		// read only that room's texture. The picks are 0 or 1 with random windows on;
		// with manual sliders in between, blend as before.
		if (n_out29p0 <= 0.0) {
			n_out34p0 = texture(dark_interior, n_out11p0).rgb;
		} else if (n_out29p0 >= 1.0 && n_out29p1 <= 0.0) {
			n_out34p0 = texture(lit_interior_1, n_out11p0).rgb * n_out23p0;
		} else if (n_out29p0 >= 1.0 && n_out29p1 >= 1.0) {
			n_out34p0 = texture(lit_interior_2, n_out11p0).rgb * n_out23p0;
		} else {
			vec3 lit_col = mix(texture(lit_interior_1, n_out11p0).rgb, texture(lit_interior_2, n_out11p0).rgb, n_out29p1) * n_out23p0;
			n_out34p0 = mix(texture(dark_interior, n_out11p0).rgb, lit_col, n_out29p0);
		}
	}


// FloatParameter:35
	float n_out35p0 = manual_curtain_type;


	vec2 n_out18p0;
// Expression:18
	n_out18p0 = vec2(0.0, 0.0);
	{
		float i = ((n_out25p0 ? 1.0 : 0.0) > 0.5) ? n_out17p0 : n_out35p0;
		float col = mod(i, 2.0);
		float row = floor(i / 2.0);
		n_out18p0 = (n_out3p0 * 0.5) + vec2(col * 0.5, row * 0.5);
	}


	vec4 n_out14p0;
// Texture2D:14
	n_out14p0 = texture(curtain_texture, n_out18p0);


// VectorDecompose:20
	float n_out20p0 = n_out14p0.x;
	float n_out20p1 = n_out14p0.y;
	float n_out20p2 = n_out14p0.z;
	float n_out20p3 = n_out14p0.w;


// Mix:19
	vec3 n_out19p0 = mix(n_out34p0, vec3(n_out14p0.xyz), vec3(n_out20p3));


// Output:0
	ALBEDO = n_out19p0;
	// Trapstar: lit rooms glow at night; curtains let some of it through.
	EMISSION = n_out34p0 * n_out29p0 * night_glow * (1.0 - n_out20p3 * 0.5);


}
