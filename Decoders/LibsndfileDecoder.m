/*
 *  Copyright (C) 2005 - 2007 Stephen F. Booth <me@sbooth.org>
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

#import "LibsndfileDecoder.h"
#import "CircularBuffer.h"

#include "SndfilePCM.h"

#define SF_INPUT_BUFFER_LEN		1024

@interface LibsndfileDecoder (Private)
- (void)	setFormat:(int)format;
- (void)	setTotalFrames:(sf_count_t)totalFrames;
@end

@implementation LibsndfileDecoder

- (id) initWithFilename:(NSString *)filename
{
	if((self = [super initWithFilename:filename])) {
		SF_INFO info = {0};
		
		_sf = sf_open([[self filename] fileSystemRepresentation], SFM_READ, &info);
		NSAssert1(NULL != _sf, @"Unable to open the input file (%s)", sf_strerror(NULL));
		
		_totalFrames = info.frames;
		[self setFormat:info.format];
		
		// Setup input format descriptor
		_pcmFormat.mFormatID			= kAudioFormatLinearPCM;
		_pcmFormat.mFormatFlags			= kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsPacked;
		
		_pcmFormat.mSampleRate			= info.samplerate;
		_pcmFormat.mChannelsPerFrame	= info.channels;
		
		switch(SF_FORMAT_SUBMASK & [self format]) {
			case SF_FORMAT_PCM_S8:			_pcmFormat.mBitsPerChannel	= 8;			break;
			case SF_FORMAT_PCM_16:			_pcmFormat.mBitsPerChannel	= 16;			break;
			case SF_FORMAT_PCM_24:			_pcmFormat.mBitsPerChannel	= 24;			break;
			case SF_FORMAT_PCM_32:			_pcmFormat.mBitsPerChannel	= 32;			break;
			case SF_FORMAT_FLOAT:
			case SF_FORMAT_DOUBLE:
				// The peak scan reads the entire file and restores the read position.
				if (info.seekable && (sf_command(_sf, SFC_CALC_SIGNAL_MAX, &_peakMagnitude, sizeof(_peakMagnitude)) || sf_error(_sf)))
					[NSException raise:@"AudioReadError" format:@"%s", sf_strerror(_sf)];
				if (_peakMagnitude >= 1.0)
					sf_command(_sf, SFC_SET_NORM_DOUBLE, NULL, SF_FALSE);
				_pcmFormat.mBitsPerChannel = 16;
				break;

			default:						_pcmFormat.mBitsPerChannel	= 16;			break;
		}
		
		_pcmFormat.mBytesPerPacket		= (_pcmFormat.mBitsPerChannel / 8) * _pcmFormat.mChannelsPerFrame;
		_pcmFormat.mFramesPerPacket		= 1;
		_pcmFormat.mBytesPerFrame		= _pcmFormat.mBytesPerPacket * _pcmFormat.mFramesPerPacket;
	}
	return self;
}

- (void) dealloc
{
	int result = sf_close(_sf);
	NSAssert1(0 == result, @"sf_close failed: %s", sf_error_number(result));
	
	[super dealloc];
}

- (int)				format								{ return _format; }

- (NSString *) sourceFormatDescription
{
	SF_FORMAT_INFO		formatInfo;
	int					result;
	
	formatInfo.format		= [self format];
	result					= sf_command(NULL, SFC_GET_FORMAT_INFO, &formatInfo, sizeof(formatInfo));
	NSAssert(YES == result, @"sf_command (SFC_GET_FORMAT_INFO) failed.");
	
	return [NSString stringWithCString:formatInfo.name encoding:NSASCIIStringEncoding];
}

- (SInt64)			totalFrames								{ return _totalFrames; }

- (BOOL)			supportsSeeking							{ return YES; }

- (SInt64) seekToFrame:(SInt64)frame
{
	_currentFrame = sf_seek(_sf, frame, SEEK_SET);
	[[self pcmBuffer] reset];
	return [self currentFrame];
}

- (void) fillPCMBuffer
{
	CircularBuffer		*buffer				= [self pcmBuffer];
	unsigned			spaceRequired		= (SF_INPUT_BUFFER_LEN / [self pcmFormat].mChannelsPerFrame) * [self pcmFormat].mBytesPerFrame;

	if([buffer freeSpaceAvailable] >= spaceRequired) {
		BOOL				fpFormat;
		sf_count_t frameCount;

		fpFormat			= (SF_FORMAT_DOUBLE == (SF_FORMAT_SUBMASK & [self format])) || (SF_FORMAT_FLOAT == (SF_FORMAT_SUBMASK & [self format]));

		// Format is floating-point
		if(fpFormat) {
			double			doubleBuffer		[SF_INPUT_BUFFER_LEN];
			frameCount = sf_readf_double(_sf, doubleBuffer, SF_INPUT_BUFFER_LEN / [self pcmFormat].mChannelsPerFrame);
			if(frameCount < 0 || sf_error(_sf))
				[NSException raise:@"AudioReadError" format:@"%s", sf_strerror(_sf)];
			size_t samples = (size_t)frameCount * [self pcmFormat].mChannelsPerFrame;
			if(samples) {
				if(!MaxPackFloatPCM16([buffer exposeBufferForWriting], doubleBuffer, samples, _peakMagnitude))
					[NSException raise:@"AudioReadError" format:@"Non-finite sample in %@", [self filename]];
				[buffer wroteBytes:samples * 2];
			}
		}
		// Format is integer
		else {
			int				intBuffer			[SF_INPUT_BUFFER_LEN];
			unsigned channels = [self pcmFormat].mChannelsPerFrame;
			frameCount = sf_readf_int(_sf, intBuffer, SF_INPUT_BUFFER_LEN / channels);
			if(frameCount < 0 || sf_error(_sf))
				[NSException raise:@"AudioReadError" format:@"%s", sf_strerror(_sf)];
			size_t bytes = [self pcmFormat].mBitsPerChannel / 8;
			if(frameCount > 0) {
				MaxPackSndfilePCM([buffer exposeBufferForWriting], intBuffer, frameCount * channels, bytes);
				[buffer wroteBytes:frameCount * channels * bytes];
			}
		}
	}
}

@end

@implementation LibsndfileDecoder (Private)

- (void)				setFormat:(int)format						{ _format = format; }
- (void)				setTotalFrames:(sf_count_t)totalFrames		{ _totalFrames = totalFrames; }

@end
