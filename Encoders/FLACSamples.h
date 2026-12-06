#pragma once
#include <stddef.h>
#include <stdint.h>

// Max supplies interleaved, signed big-endian samples.  libFLAC wants the
// same sample order with each value sign-extended to a 32-bit integer.
static inline void MaxUnpackFLACSamples(const uint8_t *input, int32_t *output, size_t count, size_t width)
{
	for(size_t i = 0; i < count; ++i) {
		int32_t value = *input++;
		if(value >= 128)
			value -= 256;
		for(size_t j = 1; j < width; ++j)
			value = value * 256 + *input++;
		output[i] = value;
	}
}
