#include "../Decoders/SndfilePCM.h"
#include "../Encoders/FLACSamples.h"
#include <assert.h>
#include <limits.h>
#include <string.h>

int main(void)
{
	const double floating[] = {-2.0, -1.0, 0, 0.5, 2.0};
	const uint8_t normalised[] = {0x80,0, 0xc0,0, 0,0, 0x20,0, 0x7f,0xff};
	uint8_t pcm[sizeof(normalised)];
	assert(MaxPackFloatPCM16(pcm, floating, 5, 2.0));
	assert(memcmp(pcm, normalised, sizeof(pcm)) == 0);
	assert(MaxPackFloatPCM16(pcm, &floating[3], 1, 0.5));
	assert(pcm[0] == 0x40 && pcm[1] == 0);
	const double invalid[] = {NAN, INFINITY};
	assert(!MaxPackFloatPCM16(pcm, invalid, 1, 1.0));
	assert(!MaxPackFloatPCM16(pcm, invalid + 1, 1, INFINITY));

	const int samples[] = {0x12345678, INT_MIN, -1, 0x00010000};
	const uint8_t expected[][4] = {{0x12,0x34,0x56,0x78}, {0x80,0,0,0}, {255,255,255,255}, {0,1,0,0}};
	for(size_t width = 1; width <= 4; ++width) {
		uint8_t output[17] = {0};
		MaxPackSndfilePCM(output, samples, 4, width);
		for(size_t i = 0; i < 4; ++i)
			assert(memcmp(output + i * width, expected[i], width) == 0);
		assert(output[4 * width] == 0);
		int32_t decoded[4];
		MaxUnpackFLACSamples(output, decoded, 4, width);
		assert(decoded[0] == (int32_t)(0x12345678u >> (32 - 8 * width)));
		assert(decoded[1] == -(INT64_C(1) << (8 * width - 1)));
		assert(decoded[2] == -1);
		assert(decoded[3] == (int32_t)(0x00010000u >> (32 - 8 * width)));
	}
}
