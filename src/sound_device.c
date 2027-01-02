#define MA_NO_ENGINE
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_GENERATION
#define MA_NO_ENCODING
#define MA_NO_NULL
#define MA_NO_MP3
#define MA_NO_FLAC
#define MINIAUDIO_IMPLEMENTATION
#include "external/miniaudio.h"

static ma_device device;
static int active;
extern void reverie_mix(float *out, const float *in, unsigned count);

static void process(ma_device *d, void *out, const void *in, ma_uint32 frames) {
    (void)d;
    reverie_mix(out, in, frames);
}

void reverie_close(void) {
    if (active) ma_device_uninit(&device);
    active = 0;
}

int reverie_open(int record, unsigned rate) {
    if (active == 1 && !record) return 1;
    reverie_close();
    ma_device_config config = ma_device_config_init(record ? ma_device_type_duplex : ma_device_type_playback);
    config.sampleRate = rate;
    config.playback.channels = config.capture.channels = 1;
    config.playback.format = config.capture.format = ma_format_f32;
    config.periodSizeInMilliseconds = 10;
    config.dataCallback = process;
    if (ma_device_init(NULL, &config, &device) != MA_SUCCESS) return 0;
    active = record ? 2 : 1;
    if (ma_device_start(&device) == MA_SUCCESS) return 1;
    reverie_close();
    return 0;
}

unsigned reverie_decode(const void *bytes, size_t length, float *out, unsigned capacity, unsigned rate) {
    ma_decoder decoder;
    ma_decoder_config config = ma_decoder_config_init(ma_format_f32, 1, rate);
    config.encodingFormat = ma_encoding_format_wav;
    if (ma_decoder_init_memory(bytes, length, &config, &decoder) != MA_SUCCESS) return 0;
    ma_uint64 frames = 0;
    ma_decoder_read_pcm_frames(&decoder, out, capacity, &frames);
    ma_decoder_uninit(&decoder);
    return (unsigned)frames;
}
