#pragma once
#include <math.h>
#include <stdbool.h>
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

// Max decodes floating-point files to signed 16-bit PCM.
static inline bool MaxPackFloatPCM16(uint8_t *output, const double *input, size_t count, double peak)
{
	if(!isfinite(peak))
		return false;
	for(size_t i = 0; i < count; ++i) {
		if(!isfinite(input[i]))
			return false;
		double sample = peak >= 1.0 ? input[i] / peak : input[i];
		int value;
		if(sample >= 1.0)
			value = INT16_MAX;
		else if(sample <= -1.0)
			value = INT16_MIN;
		else
			value = (int)(sample * 32768.0);
		uint16_t bits = (uint16_t)value;
		*output++ = (uint8_t)(bits >> 8);
		*output++ = (uint8_t)bits;
	}
	return true;
}
