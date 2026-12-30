/// What the graphics processor draws. It is compiled when the window is wanted, since the tools that
/// would do it beforehand are not a part of Xcode. `Frame`, `Strand`, `Pluck` and `Cap` are the same as
/// in Painter.swift.
enum Shader {
    static let source = """
        #include <metal_stdlib>
        using namespace metal;

        struct Frame {
            float2 size;
            float scale, time;
            float dark, energy, rise, veil;
            float2 hill, light;
            float glow, bloom, lines, weight;
            float4 ramp[8];
            float4 silk[6];
            float4 line;
            float4 flat[2];
            float4 plate, letter;
            float4 body[3];
            float4 mesh, place;
        };

        struct Strand {
            float head, tail, total, samples;
            float from, to, threads, thick;
            float2 piece, shift;
            float2 pivot;
            float zoom, settled;
            float flat, alpha, fan, pulse;
            float2 span;
            float2 ragged;
            float sway, turn;
        };

        struct Spot { float2 at; half left, right, shade, brush, hold, spare; };
        struct Pluck { float2 at; float since, force; };
        struct Cap { float2 at; float half_, alpha, lit, press, letter, spare; };

        // MARK: Chance and noise

        static float chance(float2 p) {
            float3 q = fract(float3(p.xyx) * 0.1031);
            q += dot(q, q.yzx + 33.33);
            return fract((q.x + q.y) * q.z);
        }
        static float2 way(float2 p) {
            float a = chance(p) * 6.2831853;
            return float2(cos(a), sin(a));
        }
        static float noise(float2 p) {
            float2 i = floor(p), f = fract(p);
            float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
            float a = dot(way(i), f), b = dot(way(i + float2(1, 0)), f - float2(1, 0));
            float c = dot(way(i + float2(0, 1)), f - float2(0, 1)), d = dot(way(i + float2(1, 1)), f - float2(1, 1));
            return mix(mix(a, b, u.x), mix(c, d, u.x), u.y) * 1.41;
        }
        static float layers(float2 p, int count) {
            float v = 0.0, a = 0.5;
            for (int i = 0; i < count; i++) {
                v += a * noise(p);
                p = float2x2(0.8, 0.6, -0.6, 0.8) * p * 2.03 + 7.1;
                a *= 0.5;
            }
            return v;
        }
        /// Between -1 and 1, mostly near 0. It belongs to the place, so that the grain stands still while
        /// the colours move through it.
        static float grain(float2 cell) { return chance(cell) + chance(cell + 71.0) - 1.0; }

        template <typename T> static float3 pick(constant T& colors, int count, float t) {
            float x = clamp(t, 0.0, 1.0) * float(count - 1);
            int i = min(int(x), count - 2);
            float f = x - float(i);
            return mix(colors[i].rgb, colors[i + 1].rgb, f * f * (3.0 - 2.0 * f));
        }

        struct Whole { float4 position [[position]]; float2 at; };
        vertex Whole wholeVertex(uint v [[vertex_id]]) {
            float2 p = float2(float((v << 1) & 2), float(v & 2));
            return Whole { float4(p * float2(2, -2) + float2(-1, 1), 0, 1), p };
        }

        // MARK: The ground

        /// Where a place is on the way through the colours, from 0, where there is only ground.
        static float arc(constant Frame& f, float2 p) {
            // One wide bow around a centre below the window.
            float2 centre = float2(f.hill.x, 1.0 + f.hill.y);
            float bend = noise(p * 1.25 + float2(f.time * 0.05, -f.time * 0.035)) * 0.20 + noise(p * 2.7 - f.time * 0.03) * 0.035;
            float reach = f.hill.y + 0.02 + 0.62 * f.energy;
            return (reach - distance(p, centre) - bend) / 0.56;
        }
        static float smoke(constant Frame& f, float2 p) {
            float t = f.time;
            float2 s = p * float2(1.05, 1.30) + float2(-t * 0.018, t * 0.045);
            float2 q = float2(layers(s + float2(0.0, t * 0.022), 2), layers(s + float2(5.2, 1.3 - t * 0.016), 2));
            float2 r = float2(layers(s * 1.3 + 1.7 * q + float2(1.7, 9.2) + t * 0.022, 3), layers(s * 1.3 + 1.7 * q + float2(8.3, 2.8) - t * 0.018, 3));
            float hill = exp(-1.15 * (p.x - f.hill.x) * (p.x - f.hill.x));
            float top = 1.30 - f.energy * (0.06 + 0.74 * hill);
            float level = (p.y - top) * 1.10 + r.x * 0.82 + q.y * 0.42;
            return max(0.0, level + (r.y * 0.52 + q.x * 0.20) * smoothstep(0.02, 0.45, level));
        }
        /// What wells up from the lower edge. `x` is from -1 to 1 along it, `y` the height above it.
        static float well(constant Frame& f, float2 p, float2 at) {
            float t = f.time;
            float swell = layers(float2(at.x * 1.6 + t * 0.10, t * 0.16), 2) * 0.16 + layers(p * 1.7 + float2(t * 0.05, t * 0.16), 3) * 0.34;
            float hill = 0.40 + 0.60 * exp(-1.7 * at.x * at.x);
            float v = (f.rise * hill * 0.80 + swell * smoothstep(0.0, 0.35, f.rise) - at.y) / 0.70;
            // It stays bright to its middle, with folds in it.
            float most = (f.dark > 0.5 ? 0.66 : 0.82) + 0.16 * layers(p * 2.3 - float2(t * 0.06, t * 0.12), 2);
            return v < 0.5 ? v : 0.5 + (most - 0.5) * (1.0 - exp(-(v - 0.5) / max(most - 0.5, 0.05)));
        }

        /// The light over the screen. It is clear where nothing is, and dense under the words.
        fragment float4 groundFragment(Whole in [[stage_in]], constant Frame& f [[buffer(0)]]) {
            float2 at = in.at * f.size;
            float up = f.place.w > 0.5 ? at.y : f.size.y - at.y;
            float2 p = float2((at.x - f.place.x) / 520.0, 1.0 - up / 520.0);
            float g = grain(floor(in.position.xy));
            float v = f.dark > 0.5 ? smoke(f, p) : arc(f, p);
            if (f.rise > 0.0) v = max(v, well(f, p, float2(in.at.x * 2.0 - 1.0, up / 520.0)));
            // Where two colours meet, they are scattered into each other, most of all at the outer edge.
            float loose = f.dark > 0.5 ? 0.10 : 0.15;
            v += g * loose * (0.55 + 0.45 * (1.0 - smoothstep(0.1, 0.8, v))) * (f.dark > 0.5 ? smoothstep(0.0, 0.06, v) : smoothstep(-0.35, 0.05, v));
            // What the words stand on, up from the lower edge, with a long way out to all sides.
            float bend = layers(p * 1.4 + float2(f.time * 0.030, f.time * 0.022), 3);
            float open = 1.0;
            for (int i = 0; i < 3; i++) {
                float4 b = f.body[i];
                float soft = i == 2 ? 150.0 : 230.0;
                // Wider toward the edge that it comes from, as a hill is.
                float foot = 1.0 - clamp(up / max(b.z, 1.0), 0.0, 1.0);
                float2 out = max(float2(abs(at.x - b.x) - b.y - 190.0 * foot * foot, up - b.z), 0.0);
                float far = length(out) + bend * soft * 0.62;
                open *= 1.0 - b.w * (1.0 - smoothstep(0.0, soft, far));
            }
            float cover = 1.0 - open;
            // It does not fade out, it comes apart.
            float solid = cover, between = 4.0 * cover * (1.0 - cover), tint;
            if (f.dark > 0.5) {
                tint = max(0.13 * (1.0 - solid) * (1.0 - f.veil), between * 0.15 * (1.0 - 1.4 * f.veil));
            } else {
                // Pink before it is cream. Cream over something dark would be grey.
                tint = mix(0.25, 0.135, min(1.0, f.veil / 0.46)) * (1.0 - smoothstep(0.40, 0.95, solid)) + 0.045 * between;
            }
            cover = clamp(cover + g * 1.2 * cover * (1.0 - cover), 0.0, 1.0);
            float lit = smoothstep(0.03, 0.12, v);
            float3 c = pick(f.ramp, 8, max(v, tint));
            if (f.dark > 0.5) {
                // The light of the threads on what is around them.
                float near = exp(-7.0 * distance_squared(p + float2(0.0, f.place.y / 520.0), f.light / 520.0));
                c += f.silk[2].rgb * near * f.glow * 0.16 * (1.0 + g * 0.8);
            }
            c = clamp(c + g * (f.dark > 0.5 ? 0.022 : 0.026), 0.0, 1.0);
            float a = (1.0 - (1.0 - max(cover, lit)) * (1.0 - f.veil)) * f.weight;
            return float4(c * a, a);
        }

        // MARK: The threads

        struct Out {
            float4 position [[position]];
            float across, along, own, cover, edge, lit, shade, brush, tone;
        };

        static Spot around(const device Spot* path, uint count, float d, float total) {
            float x = clamp(d / total, 0.0, 1.0) * float(count - 1);
            uint i = min(uint(x), count - 2);
            Spot a = path[i], b = path[i + 1];
            half h = half(x - float(i));
            return Spot {
                mix(a.at, b.at, x - float(i)), mix(a.left, b.left, h), mix(a.right, b.right, h), mix(a.shade, b.shade, h),
                mix(a.brush, b.brush, h), mix(a.hold, b.hold, h), 0 };
        }
        static float2 along(const device Spot* path, uint count, float d, float total) {
            d = clamp(d, 2.0, total - 2.0);
            float2 a = around(path, count, d - 2.0, total).at, b = around(path, count, d + 2.0, total).at;
            return normalize(b - a + float2(1e-5, 0));
        }
        /// How far the keys have moved a line that lies at `p`, and how much it glows.
        static float2 plucked(constant Pluck* plucks, uint count, float2 p, float side) {
            float2 out = float2(0);
            for (uint k = 0; k < count; k++) {
                Pluck q = plucks[k];
                if (q.since < 0.0 || q.since > 4.0) continue;
                float r = distance(p, q.at);
                float x = (r - q.since * 260.0) / 90.0, y = r / 110.0;
                float ring = exp(-x * x) * exp(-q.since * 1.5);
                float near = exp(-y * y) * exp(-q.since * 2.2);
                out.x += (ring * 6.0 + near * 7.0 * sin(q.since * 13.0)) * q.force * (side == 0.0 ? (p.y < q.at.y ? -1.0 : 1.0) : side);
                out.y += (ring * 0.8 + near * 0.9) * q.force;
            }
            return out;
        }

        static float2 place(constant Frame& f, constant Strand& s, const device Spot* path, uint count, float d, float o, float own, float id) {
            Spot here = around(path, count, d, s.total);
            float2 t = along(path, count, d, s.total), n = float2(-t.y, t.x);
            float hold = max(s.settled, float(here.hold));
            float time = f.time;
            // Drifting: the whole sheet sways, it turns around itself, and each thread has a little of its own.
            float begin = smoothstep(0.0, 110.0, d + s.span.x * 1000.0);
            float turn = cos(d * 0.0105 - time * 0.42 + s.from * 2.4);
            float sway = noise(float2(d * 0.0052 - time * 0.13, s.from * 0.8 + time * 0.10)) * s.sway;
            float sheet = noise(float2(d * 0.0095 - time * 0.17 + 9.0, own * 0.8 + time * 0.09)) * s.sway * 0.5;
            float drift = (own * s.fan * mix(1.0, turn, s.turn) + sway + sheet) * begin + own * 5.0;
            // On its way through the brush: close together, breathing slowly.
            float brush = float(here.brush);
            float free_ = 1.0 - s.settled;
            float tight = o * brush * (1.0 + free_ * (0.30 * sin(d * 0.013 - time * 0.9) + 0.16)) + sin(d * 0.04 + id * 1.7 + time * 1.3) * 0.7 * free_;
            if (s.span.y > 0.0) {
                // One sheet of silk that all strands share. Where they are the same line, they are measured
                // from its end, so that they move together.
                float e = d - s.total;
                float wide = s.span.y * (0.66 + 0.34 * cos(e * 0.0085 - time * 0.45));
                float wave = noise(float2(e * 0.0050 - time * 0.12, time * 0.09)) * s.sway;
                float ripple = noise(float2(e * 0.0110 - time * 0.16, o * 1.1 + time * 0.06)) * 9.0;
                // A loose bundle as wide as the key at first, which goes over into its part of the sheet.
                float loose = own * (15.0 + 5.0 * sin(d * 0.030 - time * 0.9 + s.from * 3.0)) + sin(d * 0.045 + id * 2.3 - time * 1.1) * 1.6;
                drift = mix(loose, o * wide + wave + ripple, smoothstep(10.0, 190.0, d));
            }
            float away = mix(drift, tight, smoothstep(0.0, 1.0, hold));
            float room = away > 0.0 ? float(here.left) : float(here.right), part = abs(away) / room;
            if (part > 0.55) away = sign(away) * room * (0.55 + 0.43 * (1.0 - exp(-(part - 0.55) / 0.43)));
            return here.at + t * (d - clamp(d, 0.0, s.total)) + n * away;
        }
        /// The picture of the threads ends softly, or an edge would show in their light. Below, the screen ends.
        static float within(constant Frame& f, float2 at) { return smoothstep(0.0, 40.0, min(min(at.x, f.size.x - at.x), at.y)); }
        static float4 onto(constant Frame& f, constant Strand& s, float2 p) {
            p = s.pivot + (p - s.pivot) * s.zoom + s.shift;
            return float4((p + f.place.zw) / f.size * float2(2, -2) + float2(-1, 1), 0, 1);
        }

        vertex Out threadVertex(
            uint v [[vertex_id]], uint i [[instance_id]], constant Frame& f [[buffer(0)]], constant Strand& s [[buffer(1)]],
            const device Spot* path [[buffer(2)]], constant uint& count [[buffer(3)]]
        ) {
            float id = float(i) + s.from * 40.0;
            float own = (float(i) + 0.5) / s.threads * 2.0 - 1.0;
            float o = mix(s.from, s.to, own * 0.5 + 0.5);
            float free_ = 1.0 - s.settled;
            // The threads do not begin and end at one place.
            float2 ragged = free_ * s.ragged;
            float head = s.head - ragged.x * chance(float2(id, 3.0));
            float tail = s.tail + ragged.y * chance(float2(id, 9.0));
            float ends = float(around(path, count, s.head, s.total).brush) * s.settled;
            head += ends;
            tail -= ends;
            float lower = max(tail, s.piece.x), upper = max(lower, min(head, s.piece.y));
            float d = mix(lower, upper, float(v / 2) / (s.samples - 1.0));
            float2 p = place(f, s, path, count, d, o, own, id), q = place(f, s, path, count, d + 1.0, o, own, id);
            float2 t = normalize(q - p + float2(1e-5, 0)), n = float2(-t.y, t.x);
            float side = float(v & 1) * 2.0 - 1.0;
            float thick = s.thick * (1.0 + 0.18 * sin(d * 0.031 + id * 2.1 - f.time * 0.5));
            float reach = thick + 0.75 / f.scale;
            Spot here = around(path, count, d, s.total);
            float2 t_ = along(path, count, d, s.total);
            Out out;
            out.position = onto(f, s, p + n * side * reach);
            out.across = side * reach * f.scale;
            out.edge = thick * f.scale;
            out.along = d;
            out.own = o;
            out.brush = float(here.brush);
            out.shade = float(here.shade);
            out.tone = chance(float2(id, 5.0)) - 0.5;
            out.lit = dot(float2(-t_.y, t_.x), normalize(float2(-0.55, -0.84))) * o;
            float2 fade = 0.8 * ragged + 0.5;
            out.cover = smoothstep(0.0, fade.y, d - tail) * smoothstep(0.0, fade.x, head - d) * step(tail, head);
            return out;
        }

        fragment float4 threadFragment(Out in [[stage_in]], constant Frame& f [[buffer(0)]], constant Strand& s [[buffer(1)]]) {
            float edge = clamp(in.edge - abs(in.across) + 0.5, 0.0, 1.0);
            // The colours lie across the brush, and wander along it.
            float x = in.own * 0.5 + 0.5;
            float wander = 0.14 * sin(in.along * 0.0085 - f.time * 0.30) + 0.05 * sin(in.along * 0.021 + f.time * 0.4);
            float up = sqrt(max(0.0, 1.0 - in.own * in.own));
            float light = 0.62 * in.lit + 0.50 * up;
            float v = mix(0.30 + 0.62 * x, 0.18 + 0.72 * light, 0.20 + 0.80 * s.settled) + wander + in.tone * 0.24;
            float3 c = pick(f.silk, 6, v);
            float run = (in.along - s.pulse) / 80.0;
            c = mix(c, float3(1.0, 0.95, 0.91), exp(-run * run) * 0.65);
            c *= mix(float3(1.0), float3(0.74, 0.46, 0.50), in.shade * s.settled);
            float a = edge * in.cover * s.alpha;
            float past = max(in.along - s.head, s.tail - in.along);
            float side = in.own * in.brush + in.across / f.scale;
            if (past > 0.0) a *= mix(1.0, clamp((in.brush - length(float2(past, side))) * f.scale + 0.5, 0.0, 1.0), s.settled);
            a *= within(f, in.position.xy / f.scale);
            return float4(c * a, a);
        }

        // MARK: The flat stroke

        vertex Out strokeVertex(
            uint v [[vertex_id]], constant Frame& f [[buffer(0)]], constant Strand& s [[buffer(1)]], const device Spot* path [[buffer(2)]],
            constant uint& count [[buffer(3)]], constant Pluck* plucks [[buffer(4)]], constant uint& plucked_ [[buffer(5)]]
        ) {
            float brush = float(around(path, count, s.head, s.total).brush);
            float reach = brush + 1.0;
            float d = mix(s.tail - reach, s.head + reach, float(v / 2) / (s.samples - 1.0));
            float inside = clamp(d, s.tail, s.head);
            Spot here = around(path, count, inside, s.total);
            float2 t = along(path, count, inside, s.total), n = float2(-t.y, t.x);
            float side = float(v & 1) * 2.0 - 1.0;
            float2 at = here.at + t * (d - inside);
            at += n * plucked(plucks, plucked_, at, 1.0).x * smoothstep(0.0, 60.0, inside - s.tail) * smoothstep(0.0, 60.0, s.head - inside);
            Out out;
            out.position = onto(f, s, at + n * side * reach);
            out.across = side * reach;
            out.along = d;
            out.brush = brush;
            out.own = 0; out.cover = 1; out.edge = 0; out.lit = 0; out.shade = 0; out.tone = 0;
            return out;
        }

        fragment float4 strokeFragment(Out in [[stage_in]], constant Frame& f [[buffer(0)]], constant Strand& s [[buffer(1)]]) {
            float past = max(0.0, max(in.along - s.head, s.tail - in.along));
            float a = clamp((in.brush - length(float2(past, in.across))) * f.scale * s.zoom + 0.5, 0.0, 1.0) * s.flat * s.alpha;
            // One quiet step from the start to the end, so that a crossing can be told.
            float3 c = mix(f.flat[0].rgb, f.flat[1].rgb, smoothstep(0.0, 1.0, (in.along - s.tail) / max(1.0, s.head - s.tail)));
            return float4(c * a, a);
        }

        // MARK: Lines around what is drawn, as faint as those in paper

        vertex Out lineVertex(
            uint v [[vertex_id]], uint i [[instance_id]], constant Frame& f [[buffer(0)]], constant Pluck* plucks [[buffer(1)]],
            constant uint& count [[buffer(2)]]
        ) {
            // `mesh` is their middle, and how far they reach.
            float x = f.mesh.x + mix(-2.0, 2.0, float(v / 2) / 159.0) * f.mesh.z;
            float base = f.mesh.y + (float(i) - 11.5) / 11.5 * 1.8 * f.mesh.w;
            float y = base + noise(float2(x * 0.0040 + f.time * 0.035, base * 0.0056 - f.time * 0.02)) * 20.0;
            float2 moved = plucked(plucks, count, float2(x, base), 0.0);
            float side = float(v & 1) * 2.0 - 1.0;
            float thick = 0.42 * (1.0 + moved.y * 0.8);
            float reach = thick + 0.75 / f.scale;
            Out out;
            out.position = float4((float2(x, y + moved.x * 0.7 + side * reach) + f.place.zw) / f.size * float2(2, -2) + float2(-1, 1), 0, 1);
            out.across = side * reach * f.scale;
            out.edge = thick * f.scale;
            out.along = x;
            out.own = base / f.size.y;
            out.cover = moved.y;
            float2 far = float2(x - f.mesh.x, base - f.mesh.y) / f.mesh.zw;
            out.lit = exp(-1.6 * dot(far, far));
            out.shade = 0; out.tone = 0; out.brush = 0;
            return out;
        }

        fragment float4 lineFragment(Out in [[stage_in]], constant Frame& f [[buffer(0)]]) {
            float edge = clamp(in.edge - abs(in.across) + 0.5, 0.0, 1.0);
            float3 c = mix(f.line.rgb, pick(f.silk, 6, 0.55 + 0.35 * sin(in.along * 0.008 + in.own * 4.0)), clamp(in.cover * 1.6, 0.0, 1.0));
            float a = edge * clamp(f.lines + in.cover * 0.6 * step(0.001, f.lines), 0.0, 1.0) * in.lit;
            return float4(c * a, a);
        }

        // MARK: The keys of the opening

        struct CapOut { float4 position [[position]]; float2 at, letter; float alpha, lit; float half_; };

        vertex CapOut capVertex(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& f [[buffer(0)]], constant Cap* caps [[buffer(1)]]) {
            Cap c = caps[i];
            float2 corner = float2(float(v & 1), float(v / 2)) * 2.0 - 1.0;
            float2 at = corner * (c.half_ + 1.0);
            CapOut out;
            out.position = float4((c.at + at * (1.0 - 0.07 * c.press) + f.place.zw) / f.size * float2(2, -2) + float2(-1, 1), 0, 1);
            out.at = at;
            // Each letter has a square of its own, as large as the key.
            out.letter = float2((c.letter + 0.5 + corner.x * 0.5) / 6.0, 0.5 + corner.y * 0.5);
            out.alpha = c.alpha;
            out.lit = c.lit;
            out.half_ = c.half_;
            return out;
        }

        fragment float4 capFragment(CapOut in [[stage_in]], constant Frame& f [[buffer(0)]], texture2d<float> letters [[texture(0)]]) {
            constexpr sampler s(filter::linear);
            float2 q = abs(in.at) - in.half_ + 17.0;
            float far = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 17.0;
            float shape = clamp(0.5 - far * f.scale, 0.0, 1.0);
            // A pressed key has the colours of the ground in it, and their grain.
            float2 cell = floor(in.position.xy / f.scale);
            float x = dot(in.at / in.half_, float2(0.30, 0.95)) * 0.5 + 0.5 + grain(cell) * 0.16;
            float3 lit = pick(f.silk, 6, 0.80 - 0.62 * x);
            float3 c = mix(f.plate.rgb, lit, in.lit);
            float rim = clamp(0.5 - (abs(far + 0.5) - 0.5) * f.scale, 0.0, 1.0);
            c = mix(c, f.letter.rgb, rim * 0.14 * (1.0 - in.lit));
            c = mix(c, mix(f.letter.rgb, float3(1.0, 0.965, 0.94), in.lit), letters.sample(s, in.letter).r);
            float a = shape * in.alpha * mix(f.plate.a, 1.0, in.lit);
            return float4(c * a, a);
        }

        // MARK: Light and shadow of the threads

        fragment float4 blurFragment(Whole in [[stage_in]], texture2d<float> source [[texture(0)]], constant float2& step [[buffer(0)]]) {
            constexpr sampler s(filter::linear, address::clamp_to_edge);
            float4 sum = source.sample(s, in.at) * 0.19648;
            sum += (source.sample(s, in.at + step * 1.41176) + source.sample(s, in.at - step * 1.41176)) * 0.29691;
            sum += (source.sample(s, in.at + step * 3.29412) + source.sample(s, in.at - step * 3.29412)) * 0.09447;
            sum += (source.sample(s, in.at + step * 5.17647) + source.sample(s, in.at - step * 5.17647)) * 0.01038;
            return sum;
        }

        fragment float4 haloFragment(
            Whole in [[stage_in]], texture2d<float> near [[texture(0)]], texture2d<float> far [[texture(1)]], constant Frame& f [[buffer(0)]]
        ) {
            constexpr sampler s(filter::linear, address::clamp_to_edge);
            float bloom = f.bloom * within(f, in.at * f.size);
            if (f.dark > 0.5) return float4((near.sample(s, in.at).rgb * 0.34 + far.sample(s, in.at).rgb * 0.80) * bloom, 0);
            float a = near.sample(s, in.at - float2(0.0, 5.0) / f.size).a * 0.16 + far.sample(s, in.at - float2(0.0, 15.0) / f.size).a * 0.34;
            a *= bloom;
            return float4(float3(0.62, 0.10, 0.18) * a, a);
        }
        """
}
