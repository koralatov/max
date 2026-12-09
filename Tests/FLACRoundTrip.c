#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <sndfile.h>
#include <FLAC/stream_encoder.h>
#include "../Decoders/SndfilePCM.h"
#include "../Encoders/FLACSamples.h"

int main(int argc, char **argv)
{
    enum { channels = 2, frames = 32771, block = 509 };
    static int expected[frames * channels], readback[block * channels];
    unsigned char packed[block * channels * 3];
    int32_t unpacked[block * channels];
    uint32_t seed = 17;
    for (int i = 0; i < frames * channels; ++i) {
        seed = seed * 1664525u + 1013904223u;
        expected[i] = (int32_t)(seed & 0xffffff00u);
    }
    expected[0] = INT32_MIN;
    expected[1] = 0x7fffff00;
    expected[2] = -256;
    expected[3] = 256;
    if (argc != 2 || (strcmp(argv[1], "encode") && strcmp(argv[1], "verify")))
        return 2;

    SF_INFO info = {.channels = channels, .samplerate = 96000, .format = SF_FORMAT_WAV | SF_FORMAT_PCM_24};
    sf_count_t n;
    if (!strcmp(argv[1], "encode")) {
        SNDFILE *wave = sf_open("fixture.wav", SFM_WRITE, &info);
        assert(wave && sf_writef_int(wave, expected, frames) == frames && sf_close(wave) == 0);
        info = (SF_INFO){0};
        wave = sf_open("fixture.wav", SFM_READ, &info);
        assert(wave && info.frames == frames);
        FLAC__StreamEncoder *enc = FLAC__stream_encoder_new();
        assert(enc && FLAC__stream_encoder_set_channels(enc, channels));
        assert(FLAC__stream_encoder_set_bits_per_sample(enc, 24));
        assert(FLAC__stream_encoder_set_sample_rate(enc, 96000));
        assert(FLAC__stream_encoder_init_file(enc, "out.flac", NULL, NULL) == FLAC__STREAM_ENCODER_INIT_STATUS_OK);
        while ((n = sf_readf_int(wave, readback, block)) > 0) {
            MaxPackSndfilePCM(packed, readback, n * channels, 3);
            MaxUnpackFLACSamples(packed, unpacked, n * channels, 3);
            assert(FLAC__stream_encoder_process_interleaved(enc, unpacked, n));
        }
        assert(!sf_error(wave) && !sf_close(wave) && FLAC__stream_encoder_finish(enc));
        FLAC__stream_encoder_delete(enc);
        return 0;
    }
    info = (SF_INFO){0};
    SNDFILE *decoded = sf_open("decoded.wav", SFM_READ, &info);
    assert(decoded && info.channels == channels && info.frames == frames && info.samplerate == 96000);
    assert((info.format & SF_FORMAT_SUBMASK) == SF_FORMAT_PCM_24);
    int pos = 0;
    while ((n = sf_readf_int(decoded, readback, block)) > 0) {
        assert(pos + n <= frames && memcmp(expected + pos * channels, readback, n * channels * sizeof(int)) == 0);
        pos += n;
    }
    assert(pos == frames && !sf_error(decoded) && !sf_close(decoded));
    puts("65542 samples matched");
}
