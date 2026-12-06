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

#import "Rip.h"
#import "Drive.h"

#include <IOKit/storage/IOCDTypes.h>

#include <CommonCrypto/CommonDigest.h>

@interface Rip (Private)
- (void)				setFirstSector:(NSUInteger)sector;
- (void)				setLastSector:(NSUInteger)sector;
@end

@implementation Rip

- (id) init
{
	return [self initWithFirstSector:0 lastSector:0];
}

- (id) initWithSectorRange:(SectorRange *)range
{
	return [self initWithFirstSector:[range firstSector] lastSector:[range lastSector]];
}

- (id) initWithFirstSector:(NSUInteger)firstSector lastSector:(NSUInteger)lastSector
{
	NSUInteger i;
	
	if((self = [super init])) {
		
		_sectorRange	= [[SectorRange alloc] init];

		[self setFirstSector:firstSector];
		[self setLastSector:lastSector];

		_calculateHashes	= YES;
		
		_hashes			= (unsigned char **)calloc([self length], sizeof(unsigned char *));

		if(NULL == _hashes) {
			[self release];
			return nil;
		}
		
		for(i = 0; i < [self length]; ++i) {
			_hashes[i] = NULL;
		}
		
		_filename		= nil;
		
		_errors			= [[BitArray alloc] init];
		[_errors setBitCount:[self length]];

		
		return self;
	}
	
	return nil;
}

- (void) dealloc
{
	NSUInteger i;
	
	[_sectorRange release];			_sectorRange	= nil;
	[_filename release];			_filename		= nil;
	
	for(i = 0; i < [self length]; ++i) {
		free(_hashes[i]);
	}
	
	free(_hashes);					_hashes = NULL;
	
	[_errors release];				_errors = nil;
	
	[super dealloc];
}

#pragma mark SectorRange access

- (NSUInteger)		firstSector									{ return [_sectorRange firstSector]; }
- (NSUInteger)		lastSector									{ return [_sectorRange lastSector]; }

- (NSUInteger)		length										{ return [_sectorRange length]; }
- (BOOL)			containsSector:(NSUInteger)sector			{ return [_sectorRange containsSector:sector]; }
- (BOOL)			containsSectorRange:(SectorRange *)range	{ return [_sectorRange containsSectorRange:range]; }

- (void)			setFirstSector:(NSUInteger)sector			{ [_sectorRange setFirstSector:sector]; }
- (void)			setLastSector:(NSUInteger)sector			{ [_sectorRange setLastSector:sector]; }

#pragma mark -

- (NSString *)		filename									{ return _filename; }
- (void)			setFilename:(NSString *)filename			{ [_filename release]; _filename = [filename retain]; }

#pragma mark -

- (BOOL)				calculateHashes							{ return _calculateHashes; }
- (void)				setCalculateHashes:(BOOL)calculateHashes{ _calculateHashes = calculateHashes; }

#pragma mark -

- (NSUInteger)			hashLength								{ return 32; }

- (unsigned char *)		hashForSector:(NSUInteger)sector
{
/*	if(NO == [self containsSector:sector]) {
		return NULL;
	}*/
	
	return _hashes[[_sectorRange indexForSector:sector]];
}

+ (Rip *)verifiedReadForSector:(NSUInteger)sector reads:(NSArray *)reads
              requiredMatches:(NSUInteger)required useC2:(BOOL)useC2 useHashes:(BOOL)useHashes
{
	for(NSUInteger i = 0; i < [reads count]; ++i) {
		Rip *candidate = [reads objectAtIndex:i];
		if(![candidate containsSector:sector] || (useC2 && [candidate sectorHasError:sector]))
			continue;
		NSUInteger matches = 1;
		uint8_t bytes[kCDSectorSizeCDDA];
		unsigned char *hash = NULL;
		if(useHashes)
			hash = [candidate hashForSector:sector];
		else
			[candidate getBytes:bytes forSector:sector];
		for(NSUInteger j = i + 1; matches < required && j < [reads count]; ++j) {
			Rip *other = [reads objectAtIndex:j];
			if(![other containsSector:sector] || (useC2 && [other sectorHasError:sector]))
				continue;
			if(useHashes ? [other sector:sector hasHash:hash] : [other sector:sector matchesSector:bytes])
				++matches;
		}
		if(matches == required)
			return candidate;
	}
	return nil;
}

- (BOOL)				sector:(NSUInteger)sector hasHash:(unsigned char *)hash
{
	return (0 == memcmp(hash, [self hashForSector:sector], 32/*[self hashLength]*/));
}

- (BOOL)				sector:(NSUInteger)sector matchesSector:(void *)data
{
	int8_t		buffer [ kCDSectorSizeCDDA ];
	
	[self getBytes:buffer forSector:sector];
	
	return (0 == memcmp(data, buffer, kCDSectorSizeCDDA));
}

- (NSData *)			dataForSector:(NSUInteger)sector
{
	return [self dataForSectorRange:[SectorRange sectorRangeWithSector:sector]];
}

- (NSData *)			dataForSectorRange:(SectorRange *)range
{
	NSData		*result			= nil;
	int16_t		*buffer			= NULL;

	if(NO == [self containsSectorRange:range] || nil == [self filename]) {
		return nil;
	}

	@try {
		
		// Allocate a buffer large enough to hold the desired sectors
		buffer = calloc([range length], kCDSectorSizeCDDA);
		NSAssert(NULL != buffer, NSLocalizedStringFromTable(@"Unable to allocate memory.", @"Exceptions", @""));

		// Grab the data
		[self getBytes:buffer forSectorRange:range];
		
		// Package them up
		result = [NSData dataWithBytesNoCopy:buffer length:[range byteSize]];
	}
	
	@finally {		
		if(nil == result) {
			free(buffer);
		}
	}

	return (nil != result ? [[result retain] autorelease] : nil);
}

- (void)				getBytes:(void *)buffer forSector:(NSUInteger)sector
{
	[self getBytes:buffer forSectorRange:[SectorRange sectorRangeWithSector:sector]];
}

- (void)				getBytes:(void *)buffer forSectorRange:(SectorRange *)range
{
	int			fd				= -1;
	off_t		location		= -1;
	ssize_t		bytesRead		= -1;
	
	if(NO == [self containsSectorRange:range] || nil == [self filename]) {
		return;
	}
	
	@try {
		// Zero the buffer
		bzero(buffer, [range byteSize]);
		
		// Open the file for reading
		fd = open([_filename fileSystemRepresentation], O_RDONLY, S_IRUSR | S_IWUSR | S_IRGRP | S_IROTH);
		NSAssert(-1 != fd, NSLocalizedStringFromTable(@"Unable to locate the input file.", @"Exceptions", @""));
		
		// Seek to the offset for the first sector
		location	= kCDSectorSizeCDDA * [_sectorRange indexForSector:[range firstSector]];
		size_t done = 0;
		while(done < [range byteSize]) {
			bytesRead = pread(fd, (uint8_t *)buffer + done, [range byteSize] - done, location + done);
			if(bytesRead < 0 && errno == EINTR)
				continue;
			if(bytesRead <= 0)
				[NSException raise:@"RipIOException" format:@"Unable to read sector %lu", (unsigned long)[range firstSector]];
			done += (size_t)bytesRead;
		}
	}
	
	@finally {
		if(-1 != fd) {
			close(fd);
		}
	}
}

- (void)				setData:(NSData *)data forSector:(NSUInteger)sector
{
	[self setData:data forSectorRange:[SectorRange sectorRangeWithSector:sector]];
}

- (void)				setData:(NSData *)data forSectorRange:(SectorRange *)range
{
	if([range byteSize] != [data length]) {
		[NSException raise:NSInvalidArgumentException format:@"Incorrect sector data length"];
	}
	
	[self setBytes:[data bytes] forSectorRange:range];
}

- (void)				setBytes:(const void *)buffer forSector:(NSUInteger)sector
{
	[self setBytes:buffer forSectorRange:[SectorRange sectorRangeWithSector:sector]];
}

- (void)				setBytes:(const void *)buffer forSectorRange:(SectorRange *)range
{
	int				fd				= -1;
	off_t			location		= -1;
	ssize_t			bytesWritten	= -1;
	NSUInteger		i				= 0;
	NSUInteger		arrayIndex		= 0;
	uint8_t			sector			[ kCDSectorSizeCDDA ];
	unsigned char	hash			[ 32 ];
	
	if(NO == [self containsSectorRange:range]  || nil == [self filename]) {
		return;
	}
	
	@try {
		
		// Open the file for writing
		fd = open([_filename fileSystemRepresentation], O_WRONLY, S_IRUSR | S_IWUSR | S_IRGRP | S_IROTH);
		NSAssert(-1 != fd, NSLocalizedStringFromTable(@"Unable to locate the output file.", @"Exceptions", @""));
		
		// Seek to the offset for the first sector
		location	= kCDSectorSizeCDDA * [_sectorRange indexForSector:[range firstSector]];
		size_t done = 0;
		while(done < [range byteSize]) {
			bytesWritten = pwrite(fd, (uint8_t *)buffer + done, [range byteSize] - done, location + done);
			if(bytesWritten < 0 && errno == EINTR)
				continue;
			if(bytesWritten <= 0)
				[NSException raise:@"RipIOException" format:@"Unable to write sector %lu", (unsigned long)[range firstSector]];
			done += (size_t)bytesWritten;
		}
		
		if(NO == [self calculateHashes]) {
			return;
		}
		
		// Compute the hash value for each sector and store them
		for(i = 0; i < [range length]; ++i) {
			arrayIndex = [_sectorRange indexForSector:[range firstSector] + i];
			
			// Extract the sector's bytes
			memcpy(sector, buffer + (kCDSectorSizeCDDA * i), kCDSectorSizeCDDA);
			
			// Compute the SHA-256 for the sector
			CC_SHA256(sector, kCDSectorSizeCDDA, hash);
			
			// Allocate space for the hash
			_hashes[arrayIndex] = calloc(32, sizeof(unsigned char));
			NSAssert(NULL != _hashes[arrayIndex], NSLocalizedStringFromTable(@"Unable to allocate memory.", @"Exceptions", @""));
			
			// Copy the hash value
			memcpy(_hashes[arrayIndex], hash, 32 * sizeof(unsigned char));
		}
	}
	
	@finally {
		if(-1 != fd) {
			close(fd);
		}
	}
}

#pragma mark -

- (BOOL)				sectorHasError:(NSUInteger)sector
{
	return [_errors valueAtIndex:(sector - [self firstSector])];
}

- (void)				setErrorFlag:(BOOL)errorFlag forSector:(NSUInteger)sector
{
	[_errors setValue:errorFlag forIndex:(sector - [self firstSector])];
}

- (void)				setErrorFlags:(const void *)errorFlags forSectorRange:(SectorRange *)range
{
	const uint8_t *flags = errorFlags;
	for(NSUInteger i = 0; i < [range length]; ++i) {
		BOOL hasError = NO;
		for(NSUInteger j = 0; j < kCDSectorSizeErrorFlags; ++j) {
			if(flags[i * kCDSectorSizeErrorFlags + j]) {
				hasError = YES;
				break;
			}
		}
		[self setErrorFlag:hasError forSector:[range firstSector] + i];
	}
}

@end
