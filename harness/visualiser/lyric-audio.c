#include "../../tweak/Sources/Shared/ShaderPort/SGPortLyricAudio.h"
#include <assert.h>
#include <stdio.h>

static SGPortLyricAudio sample(int fps) {
    SGPortLyricAudio light = {0};
    float bins[128] = {[127] = 1}, wave[256] = {[255] = -.5f};
    for (int i = 0; i < fps / 3; ++i)
        SGPortSmoothLyrics(&light, 1.f / fps, .75f, .5f, bins, wave);
    assert(light.bass > .7f && light.bass < .75f);
    assert(light.spectrum[127] > .95f && light.spectrum[0] == 0);
    assert(light.wave[255] < -.48f && light.wave[0] == 0);
    bins[127] = wave[255] = 0;
    for (int i = 0; i < fps / 3; ++i)
        SGPortSmoothLyrics(&light, 1.f / fps, 0, 0, bins, wave);
    return light;
}

int main(void) {
    assert(SGPortLyricNeedsAudio(false, 1, 1, .9f));
    assert(!SGPortLyricNeedsAudio(true, 1, 1, .9f));
    assert(!SGPortLyricNeedsAudio(false, 0, 1, .9f));
    assert(!SGPortLyricNeedsAudio(false, 1, 0, .9f));
    assert(!SGPortLyricNeedsAudio(false, 1, 1, 0));
    assert(SGPortLyricNeedsAudio(false, 1, .05f, .05f));
    SGPortLyricAudio a = sample(15), b = sample(30);
    assert(a.mid > .08f && a.mid < .13f && fabsf(a.mid - b.mid) < .0001f);
    assert(fabsf(a.spectrum[127] - b.spectrum[127]) < .0001f);
    assert(fabsf(a.wave[255] - b.wave[255]) < .0001f);
    float bins[128] = {0}, wave[256] = {0};
    for (int i = 0; i < 60; ++i)
        SGPortSmoothLyrics(&a, 1.f / 30, 0, 0, bins, wave);
    assert(a.bass < .001f && a.spectrum[127] < .001f && fabsf(a.wave[255]) < .001f);
    puts("Lyric audio response passed");
    return 0;
}
