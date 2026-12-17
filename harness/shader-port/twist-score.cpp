// Generate the 16-count pose texture for Twist Contest without a video decoder.
// From a scratch directory, compile this file with a C++14 compiler, run the
// binary and encode its count.rgb output as lossless RGB8, with no scaling.
// ffmpeg -f rawvideo -pixel_format rgb24 -video_size 257x32 -i count.rgb -frames:v 1 Count.png
// Copy Count.png beside Steps.png and update the slot 3 SHA-256 in the manifest.
// Rows 0..14 are hip, shoulder, neck, two arms and two legs (three joints per
// limb). Row 15 pads the block. The second dancer starts at row 16.
#include <string.h>
// The diner twist. Coordinates are in the still's stage, Y down, Z toward the lens.
// The solved joint table is sampled in the Metal pass at the current music phase.
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
struct V {
    float x, y, z;
    V operator+(V b) const { return {x + b.x, y + b.y, z + b.z}; }
    V operator-(V b) const { return {x - b.x, y - b.y, z - b.z}; }
    V operator*(float a) const { return {x * a, y * a, z * a}; }
};
static float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static float len(V a) { return sqrtf(dot(a, a)); }
static V unit(V a) { return a * (1.0f / len(a)); }
static float rad(float a) { return a * .01745329252f; }
static float cs(float a) { return cosf(rad(a)); }
static float sn(float a) { return sinf(rad(a)); }
static float ease(float u) {
    u = fmaxf(0, fminf(u, 1));
    return u * u * (3 - 2 * u);
}
static float lerp(float a, float b, float u) { return a + (b - a) * u; }
// Side-on travel, hip drop and swivel, spine angle and shoulder rotation,
// nod, near upper arm & forearm, far upper arm & forearm and hand angle.
// Arms measure from the direction of travel, in degrees. One key every half beat.
static const float mia[32][11] = {// lean into the first walk, then lead him back
                                  {0, 0, -14, 2, 16, 4, 68, -47, 56, -35, 17},
                                  {14, -9, 17, -4, -14, 0, 83, -26, 68, -51, 31},
                                  {48, 11, 32, -10, -27, -10, 51, -46, 79, -14, 6},
                                  {56, -3, -5, -7, 4, -4, 31, -31, 56, -12, 24},
                                  {62, 21, -35, 1, 27, 8, 63, -12, 21, -30, 36},
                                  {41, 1, -6, 8, 7, 4, 82, -23, 35, -31, 27},
                                  {-6, 7, 24, 13, -24, 6, 98, -40, 70, -10, 0},
                                  {-25, -5, -8, 7, 7, -4, 84, -64, 91, -25, -18},
                                  // reach overhead, take the weight on the back foot and kick
                                  {-32, 16, -31, -3, 24, -4, 53, -63, 109, 5, -33},
                                  {-43, 1, -6, -7, 15, -9, 7, -69, 99, 19, -63},
                                  {-35, -13, 24, -8, -20, -13, -39, -79, 94, 36, -76},
                                  {-19, -8, 16, -3, -24, -6, -47, -85, 69, 31, -94},
                                  {-6, 5, -26, -9, 8, -1, -28, -72, 76, 27, -88},
                                  {8, 1, -13, -6, 23, -6, -6, -55, 89, 20, -40},
                                  {33, 28, 25, 8, -18, 17, 29, -12, 111, 7, 10},
                                  {24, 13, 18, 10, -14, 10, 69, 14, 78, 21, 29},
                                  // swim across the body and answer the other dancer
                                  {-1, 12, -29, 1, 26, 1, 98, 3, 36, 8, 29},
                                  {-6, -7, 2, -3, 11, -4, 83, -39, 12, -13, 7},
                                  {17, 10, 33, -7, -32, -2, 54, -61, 35, -17, -15},
                                  {34, -1, 3, -2, -11, 5, 33, -66, 67, -9, -22},
                                  {45, 32, -32, 11, 29, 18, 12, -18, 102, 9, 6},
                                  {20, 16, -18, 4, 25, 8, 27, 3, 89, -19, 33},
                                  {-7, 6, 22, -10, -18, -2, 73, -9, 46, -52, 17},
                                  {-17, -6, 6, -9, 3, -14, 100, 21, 11, -59, 42},
                                  // a low double twist, quick step in, draw back to the pickup
                                  {-21, 24, -34, 2, 28, 5, 107, 19, 6, -36, 31},
                                  {-5, 11, -5, 5, 7, 6, 84, 4, 21, -18, 17},
                                  {32, 36, 34, 11, -31, 14, 45, -19, 60, 9, 25},
                                  {55, 20, 8, 3, -15, 4, 56, -46, 73, -25, 17},
                                  {54, -3, -28, -9, 21, -8, 32, -24, 58, -35, 20},
                                  {18, -10, -13, -5, 14, 0, 48, -43, 39, -56, 7},
                                  {-10, 15, 28, 5, -22, 9, 74, -66, 62, -34, -7},
                                  {-9, 3, 12, 5, -13, 4, 83, -51, 78, -17, 5}};
static const float vin[32][11] = {{0, 6, 13, 12, -15, 15, 66, -56, 147, 28, -75},
                                  {-13, -7, -13, 5, 10, 6, 52, -38, 132, 41, -47},
                                  {-26, 20, -30, -3, 30, -3, 36, -16, 113, 19, -29},
                                  {-36, 4, -8, -5, 10, -1, 42, -35, 87, 3, -48},
                                  {-28, 11, 29, 6, -26, 14, 74, -69, 45, -21, -64},
                                  {-6, 2, 16, 15, -12, 20, 89, -45, 33, -38, -60},
                                  {25, 26, -26, 16, 18, 23, 108, 0, 27, -31, -29},
                                  {37, 10, -11, 3, 2, 10, 98, 15, 55, -27, 3},
                                  // shift backwards and lower into a two-count dip
                                  {29, 3, 34, -8, -29, -3, 71, 8, 83, -9, -10},
                                  {0, -5, 14, -13, -17, -7, 47, -18, 111, 15, -24},
                                  {-26, 20, -26, -5, 25, 6, 38, -42, 124, 17, -64},
                                  {-41, 14, -12, 1, 16, 11, 65, -53, 125, 27, -65},
                                  {-42, 43, 32, 13, -28, 21, 93, -24, 104, 0, -24},
                                  {-30, 29, 1, 17, -7, 25, 108, 3, 62, 1, 3},
                                  {-16, 39, -31, 8, 25, 13, 88, 3, 37, -13, 12},
                                  {5, 12, -8, 3, 11, 7, 59, -24, 57, -35, -27},
                                  // a heel dig while he moves his fist past his eyes, then a long reach
                                  {19, 6, 24, -6, -24, -3, 44, -58, 85, -35, -70},
                                  {38, -7, 17, -10, -21, 5, 25, -86, 106, 12, -91},
                                  {41, 9, -33, -5, 28, 9, 18, -67, 130, 32, -80},
                                  {18, -1, -14, 3, 16, 1, 21, -35, 126, 41, -38},
                                  {-24, 15, 29, 9, -21, 8, 30, -6, 142, 31, -9},
                                  {-40, 6, 8, 6, -12, 7, 57, -2, 137, 42, -3},
                                  {-22, 29, -27, 2, 25, 14, 91, -24, 116, 12, -30},
                                  {6, 8, -14, -3, 10, 2, 103, 4, 73, -32, -6},
                                  // kick-ball-change, unwind
                                  {39, -3, 30, -10, -26, -6, 112, 15, 49, -47, 21},
                                  {34, 7, 17, -5, -14, -2, 92, -6, 36, -36, -13},
                                  {8, 23, -27, 7, 23, 12, 61, -36, 70, -16, -29},
                                  {-17, 9, -9, 10, 15, 15, 40, -57, 108, 17, -55},
                                  {-26, 10, 26, -2, -22, 0, 22, -45, 134, 32, -38},
                                  {-23, -4, 7, -4, -10, -5, 28, -30, 124, 35, -33},
                                  {1, 22, -24, 9, 17, 6, 64, -17, 111, 13, -24},
                                  {13, 9, -14, 15, 11, 19, 82, -44, 130, 18, -39}};
struct Step {
    float start, stop, x, lift, kick;
};
// Zeros between steps are contacts. The pivot stays fixed through hip rotation.
static const Step routes[4][12] = {{{0, .9, 95, 32, 0},
                                    {2.71, 3.48, 4, 39, 0},
                                    {4.43, 5.05, -31, 30, -44},
                                    {5.13, 6.37, 45, 74, 100},
                                    {7.21, 7.68, 0, 31, 0},
                                    {8.14, 9.15, 81, 32, 0},
                                    {10.94, 11.68, -8, 46, 0},
                                    {12.62, 13.55, 79, 34, 0},
                                    {14.37, 15.38, 16, 39, 0}},
                                   {{.91, 1.66, 17, 22, 0},
                                    {1.91, 2.7, -65, 31, 0},
                                    {3.48, 4.4, -42, 43, -35},
                                    {6.41, 7.2, 12, 25, 0},
                                    {7.7, 8.1, -28, 29, 0},
                                    {9.33, 10.06, 19, 22, 0},
                                    {10.12, 10.92, -55, 30, 0},
                                    {11.71, 12.55, 6, 39, 0},
                                    {13.64, 14.3, -15, 29, 0},
                                    {15.4, 16, -27, 32, 0}},
                                   {{.81, 1.61, 14, 37, -40},
                                    {2.51, 3.32, 79, 35, 0},
                                    {4.28, 5.15, -11, 50, 0},
                                    {6.01, 6.92, 29, 39, 0},
                                    {7.74, 8.83, 94, 63, 87},
                                    {9.63, 10.46, -10, 55, 0},
                                    {11.34, 12.41, 83, 75, 98},
                                    {13.37, 14.21, -3, 34, 0},
                                    {14.89, 15.82, 15, 36, -33}},
                                   {{0, .77, -71, 38, -24},
                                    {1.69, 2.42, -2, 29, 0},
                                    {3.53, 4.27, -72, 34, 0},
                                    {5.17, 5.83, -45, 23, 0},
                                    {6.98, 7.72, -15, 28, 0},
                                    {8.91, 9.61, -57, 46, -28},
                                    {10.54, 11.25, 2, 27, 0},
                                    {12.53, 13.21, -64, 38, 0},
                                    {14.27, 14.88, -32, 38, -16}}};
static unsigned char table[32][257][3];
static int side, frame;
static float low = 255, high = 0;
static void put(int i, V a, float base, float angle = 0) {
    float c[3] = {a.x / 2 + 128, (a.y + 0.164f * a.z - base) / 2 + 128, angle + 128};
    for (int k = 0; k < 3; k++) {
        low = fminf(low, c[k]);
        high = fmaxf(high, c[k]);
        if (c[k] < 0 || c[k] > 255) {
            fprintf(stderr, "overflow %d %d %d %.1f\n", frame, i, k, c[k]);
            exit(1);
        }
        table[i + side * 16][frame][k] = (unsigned char)(c[k] + 0.5f);
    }
}
static float key(float beat, int col) {
    auto a = side ? vin : mia;
    float f = beat * 2;
    int i = (int)f;
    float t = f - i;
    float x = a[(i + 31) % 32][col], y = a[i % 32][col], z = a[(i + 1) % 32][col], w = a[(i + 2) % 32][col];
    return y + .5f * t * ((z - x) + t * ((2 * x - 5 * y + 4 * z - w) + t * (3 * y - x - 3 * z + w)));
}
static void solve(float beat) {
    float stride = key(beat, 0), yaw = key(beat, 2), lean = key(beat, 3), chest = key(beat, 4);
    V root = {stride, 366 + key(beat, 1), 0};
    V foot[2], socket[2];
    float lift[2] = {}, pitch[2] = {};
    for (int i = 0; i < 2; i++) {
        float near = i ? -1 : 1;
        float current = side ? (i ? -32 : 15) : (i ? -27 : 16);
        for (Step s : routes[side * 2 + i]) {
            if (s.stop == 0 || beat < s.start) break;
            if (beat >= s.stop) {
                current = s.x;
                continue;
            }
            float f = (beat - s.start) / (s.stop - s.start);
            float travel = ease(f);
            float up = sn(180 * travel);
            lift[i] = s.lift * up;
            current = lerp(current, s.x, travel) + s.kick * up;
            pitch[i] = up * (s.kick > 0 ? -27 : 18);
            break;
        }
        pitch[i] += fminf(0, yaw * near) * .30f;
        float z = near * 59;
        float x = current + 16 * (1 - cs(yaw));
        foot[i] = {x, 622 - lift[i] - fmaxf(0, pitch[i] * .36f), z};
        socket[i] = {near * 30 * sn(yaw), 0, near * 30 * cs(yaw)};
        // The hinge at the planted leg limits elevation, including at a long stride.
        V diff = foot[i] - root - socket[i];
        float reach = sqrtf(fmaxf(1, 281 * 281 - diff.x * diff.x - diff.z * diff.z));
        root.y = fmaxf(root.y, foot[i].y - reach);
    }
    put(0, root, 370, yaw);
    V axis = {sn(lean), -cs(lean), 0};
    V hub = root + axis * (side ? 173.f : 175.f);
    put(1, hub, 200, chest);
    V neck = hub + axis * 32;
    put(2, neck, 160, key(beat, 5));
    for (int i = 0; i < 2; i++) {
        float near = i ? -1 : 1;
        V hip = root + socket[i], span = foot[i] - hip;
        V aim = unit(span);
        float plane = yaw * .99f - near * 17;
        V front = {cs(plane), 0, -sn(plane)};
        V swing = unit(front - aim * dot(front, aim));
        float L = len(span);
        float reach = (L * L + 139 * 139 - 145 * 145) / (2 * L);
        V knee = hip + aim * reach + swing * sqrtf(fmaxf(0, 139 * 139 - reach * reach));
        put(9 + i * 3, hip, 370, yaw);
        put(10 + i * 3, knee, 500, lift[i]);
        put(11 + i * 3, foot[i], 620, pitch[i]);
        float roll = near * sn(chest);
        V shoulder = hub + V{roll * 51, -roll * 13, near * 52 * cs(chest)};
        float shoulderAngle = key(beat, 6 + i * 2), elbowAngle = key(beat, 7 + i * 2);
        float armPlane = chest * .52f - near * 21;
        V upper = {cs(shoulderAngle) * cs(armPlane), sn(shoulderAngle), -cs(shoulderAngle) * sn(armPlane)};
        V lower = {cs(elbowAngle) * cs(chest * .77f + near * 12), sn(elbowAngle),
                   -cs(elbowAngle) * sn(chest * .77f + near * 12)};
        V elbow = shoulder + upper * (side ? 96.f : 87.f), wrist = elbow + lower * (side ? 81.f : 76.f);
        float wristAngle = i ? (side ? elbowAngle * .84f : elbowAngle * .58f + 25) : key(beat, 10);
        put(3 + i * 3, shoulder, 200, armPlane);
        put(4 + i * 3, elbow, 210, armPlane);
        put(5 + i * 3, wrist, 200, wristAngle);
    }
    if (lift[0] > .01f && lift[1] > .01f) {
        fprintf(stderr, "airborne %.3f\n", beat);
        exit(2);
    }
}
int main() {
    for (side = 0; side < 2; side++) {
        for (frame = 0; frame <= 256; frame++) {
            // Answer an eighth of a beat after the lead.
            float beat = fmodf((float)frame / 16 + (side ? 15.875f : 0), 16.f);
            solve(beat);
        }
    }
    printf("256 intervals, 16 counts. Encoded range %.1f..%.1f. At least one foot planted in each frame.\n", low,
           high);
    for (int row = 0; row < 32; row++) {
        if (memcmp(table[row][0], table[row][256], 3) != 0) {
            fprintf(stderr, "loop seam on row %d\n", row);
            return 3;
        }
    }
    FILE *out = fopen("count.rgb", "wb");
    if (!out) return 4;
    size_t written = fwrite(table, 1, sizeof(table), out);
    return fclose(out) == 0 && written == sizeof(table) ? 0 : 5;
}
