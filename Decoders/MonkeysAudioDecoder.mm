/*
 *  Copyright (C) 2005 - 2020 Stephen F. Booth <me@sbooth.org>
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  This program is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with this program; if not, write to the Free Software
 *  Foundation, Inc., 59 Temple Place, Suite 330, Boston, MA  02111-1307  USA
 */

#import "MonkeysAudioDecoder.h"
#import "CircularBuffer.h"

#include "../Utilities/ApePCM.h"
#include <mac/All.h>
#include <mac/MACLib.h>
#include <mac/IO.h>
#include <mac/CharacterHelper.h>
#include <memory>

#define SELF_DECOMPRESSOR	(reinterpret_cast<APE::IAPEDecompress *>(_decompressor))

@implementation MonkeysAudioDecoder

- (id) initWithFilename:(NSString *)filename
{
	if((self = [super initWithFilename:filename])) {
		int result;
		
		// Setup converter
		std::unique_ptr<APE::str_utfn[]> chars(APE::CAPECharacterHelper::GetUTF16FromANSI([[self filename] fileSystemRepresentation]));
		NSAssert(chars.get() != NULL, NSLocalizedStringFromTable(@"Unable to allocate memory.", @"Exceptions", @""));
		
		_decompressor = (void *)CreateIAPEDecompress(chars.get(), &result, true, false, false);
		NSAssert(NULL != _decompressor && ERROR_SUCCESS == result, @"Unable to open the input file.");
		
		// Setup input format descriptor
		_pcmFormat.mFormatID			= kAudioFormatLinearPCM;
		_pcmFormat.mFormatFlags			= kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsPacked;
		
		_pcmFormat.mSampleRate			= SELF_DECOMPRESSOR->GetInfo(APE::IAPEDecompress::APE_INFO_SAMPLE_RATE);
		_pcmFormat.mChannelsPerFrame	= (UInt32)SELF_DECOMPRESSOR->GetInfo(APE::IAPEDecompress::APE_INFO_CHANNELS);
		_pcmFormat.mBitsPerChannel		= (UInt32)SELF_DECOMPRESSOR->GetInfo(APE::IAPEDecompress::APE_INFO_BITS_PER_SAMPLE);
		
		if(SELF_DECOMPRESSOR->GetInfo(APE::IAPEDecompress::APE_INFO_FORMAT_FLAGS) & APE_FORMAT_FLAG_FLOATING_POINT)
			[NSException raise:@"AudioFormatError" format:@"Floating-point APE input requires a float-preserving decoder"];
		_pcmFormat.mBytesPerPacket		= (_pcmFormat.mBitsPerChannel / 8) * _pcmFormat.mChannelsPerFrame;
		_pcmFormat.mFramesPerPacket		= 1;
		_pcmFormat.mBytesPerFrame		= _pcmFormat.mBytesPerPacket * _pcmFormat.mFramesPerPacket;
		
	}
	return self;
}

- (void) dealloc
{
	delete SELF_DECOMPRESSOR;
	
	[super dealloc];
}

- (NSString *)		sourceFormatDescription			{ return [NSString stringWithFormat:@"%@, %u channels, %u Hz", NSLocalizedStringFromTable(@"Monkey's Audio", @"General", @""), [self pcmFormat].mChannelsPerFrame, (unsigned)[self pcmFormat].mSampleRate]; }

- (SInt64)			totalFrames						{ return SELF_DECOMPRESSOR->GetInfo(APE::IAPEDecompress::APE_DECOMPRESS_TOTAL_BLOCKS); }
//- (SInt64)			currentFrame					{ return _myCurrentFrame; }

- (BOOL)			supportsSeeking					{ return YES; }

- (SInt64) seekToFrame:(SInt64)frame
{
	NSParameterAssert(0 <= frame && frame < [self totalFrames]);

	int result = SELF_DECOMPRESSOR->Seek(frame);
	if(ERROR_SUCCESS == result)
		_currentFrame = frame;
	
	return (ERROR_SUCCESS == result ? _currentFrame : -1);
}

- (void) fillPCMBuffer
{
	CircularBuffer		*buffer				= [self pcmBuffer];
	int					result;
	APE::intn			blockSize;
	APE::int64			samplesRead;
	void				*rawBuffer;

	
	blockSize	= SELF_DECOMPRESSOR->GetInfo(APE::IAPEDecompress::APE_INFO_BLOCK_ALIGN);
	NSAssert(0 != blockSize, @"Unable to determine the Monkey's Audio block size.");

	rawBuffer	= [buffer exposeBufferForWriting];
	
	APE::IAPEDecompress::APE_GET_DATA_PROCESSING processing = { false, false, false };
	result		= SELF_DECOMPRESSOR->GetData((unsigned char *)rawBuffer, [buffer freeSpaceAvailable] / blockSize, &samplesRead, &processing);
	NSAssert(ERROR_SUCCESS == result, @"Monkey's Audio invalid checksum.");

	MaxConvertApePCM((uint8_t *)rawBuffer, samplesRead * _pcmFormat.mChannelsPerFrame, _pcmFormat.mBitsPerChannel / 8);

	[buffer wroteBytes:samplesRead * blockSize];
}

@end
