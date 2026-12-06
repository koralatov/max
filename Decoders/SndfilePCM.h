#pragma once
#include <stddef.h>
#include <stdint.h>

// libsndfile returns left-aligned integers.  Max consumes packed big-endian PCM.
static inline void MaxPackSndfilePCM(uint8_t *output, const int *input, size_t count, size_t bytes)
{
	for(size_t i = 0; i < count; ++i) {
		uint32_t value = (uint32_t)input[i];
		for(size_t b = 0; b < bytes; ++b) {
			*output++ = (uint8_t)(value >> 24);
			value <<= 8;
		}
	}
}
