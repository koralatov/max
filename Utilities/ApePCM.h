#pragma once
#include <stddef.h>
#include <stdint.h>

// Convert between signed big-endian Max PCM and little-endian WAVE PCM.
// Applying this conversion twice restores the original samples.
static inline void MaxConvertApePCM(uint8_t *data, size_t count, size_t width)
{
	for(size_t i = 0; i < count; ++i, data += width) {
		if(width == 1)
			data[0] ^= 0x80;
		for(size_t j = 0; j < width / 2; ++j) {
			uint8_t temp = data[j];
			data[j] = data[width - 1 - j];
			data[width - 1 - j] = temp;
		}
	}
}
