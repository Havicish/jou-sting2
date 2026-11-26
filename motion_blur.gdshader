shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 viewport_size = vec2(1920.0, 1080.0);
uniform vec2 curr_cam_pos = vec2(0.0, 0.0);
uniform vec2 prev_cam_pos = vec2(0.0, 0.0);
uniform float curr_cam_rot = 0.0;
uniform float prev_cam_rot = 0.0;
uniform float curr_cam_zoom = 1.0;
uniform float prev_cam_zoom = 1.0;
uniform float intensity = 1.0;
uniform int samples = 8;

vec2 rotate_vec(vec2 v, float angle) {
  float c = cos(angle);
  float s = sin(angle);
  return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

vec2 world_from_uv(vec2 uv, vec2 cam_pos, float cam_rot, float cam_zoom) {
  vec2 screen = (uv - vec2(0.5, 0.5)) * viewport_size;
  vec2 world_offset = rotate_vec(screen / max(cam_zoom, 0.0001), -cam_rot);
  return cam_pos + world_offset;
}

vec2 uv_from_world(vec2 world, vec2 cam_pos, float cam_rot, float cam_zoom) {
  vec2 camera_space = world - cam_pos;
  vec2 screen = rotate_vec(camera_space, cam_rot) * cam_zoom;
  return screen / viewport_size + vec2(0.5, 0.5);
}

void fragment() {
  vec2 uv = SCREEN_UV;

  vec2 world = world_from_uv(uv, curr_cam_pos, curr_cam_rot, curr_cam_zoom);
  vec2 prev_uv = uv_from_world(world, prev_cam_pos, prev_cam_rot, prev_cam_zoom);
  vec2 motion = clamp(uv - prev_uv, vec2(-0.35, -0.35), vec2(0.35, 0.35));
  vec2 blur_step = motion * intensity;

  vec4 accum = textureLod(screen_tex, uv, 0.0);
  float weight = 1.0;

  for (int i = 1; i <= 32; i++) {
    if (i > samples) {
      break;
    }

    float t = float(i) / float(samples);
    vec2 offset = blur_step * t;

    accum += textureLod(screen_tex, uv + offset, 0.0);
    accum += textureLod(screen_tex, uv - offset, 0.0);
    weight += 2.0;
  }

  COLOR = accum / weight;
}
