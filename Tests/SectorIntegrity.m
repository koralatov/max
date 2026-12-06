#import "Drive.h"
#import "Rip.h"
#include <IOKit/storage/IOCDTypes.h>
#include <assert.h>
#include <unistd.h>

int main(void)
{
	@autoreleasepool {
		BitArray *bits = [[[BitArray alloc] init] autorelease];
		[bits setBitCount:129];
		[bits setAllOnes];
		for(NSUInteger i = 0; i < 129; ++i) {
			[bits setValue:NO forIndex:i];
			assert(![bits valueAtIndex:i] && [bits countOfOnes] == 128);
			[bits setValue:YES forIndex:i];
		}
		assert([bits allOnes]);

		char path[] = "/tmp/max-sector-test-XXXXXX";
		int fd = mkstemp(path);
		assert(fd >= 0);
		close(fd);
		@try {
			Rip *rip = [[[Rip alloc] initWithFirstSector:100 lastSector:101] autorelease];
			[rip setFilename:[NSString stringWithUTF8String:path]];
			uint8_t first[kCDSectorSizeCDDA] = {1};
			uint8_t second[kCDSectorSizeCDDA] = {2};
			[rip setBytes:second forSector:101];
			[rip setBytes:first forSector:100];
			assert([rip sector:100 matchesSector:first]);
			assert([rip sector:101 matchesSector:second]);
			NSMutableArray *reads = [NSMutableArray arrayWithObject:rip];
			for(int i = 0; i < 2; ++i) {
				Rip *pass = [[[Rip alloc] initWithFirstSector:100 lastSector:100] autorelease];
				NSString *name = [[rip filename] stringByAppendingFormat:@".%d", i];
				assert([[NSFileManager defaultManager] createFileAtPath:name contents:nil attributes:nil]);
				[pass setFilename:name];
				[pass setBytes:i == 0 ? second : first forSector:100];
				[reads addObject:pass];
				for(int hash = 0; hash <= 1; ++hash) {
					Rip *match = [Rip verifiedReadForSector:100 reads:reads requiredMatches:2 useC2:YES useHashes:hash];
					assert(i == 0 ? match == nil : match == rip);
				}
			}
			[[reads lastObject] setErrorFlag:YES forSector:100];
			assert(![Rip verifiedReadForSector:100 reads:reads requiredMatches:2 useC2:YES useHashes:YES]);
			for(Rip *pass in reads)
				if(pass != rip) unlink([[pass filename] fileSystemRepresentation]);
			uint8_t flags[2 * kCDSectorSizeErrorFlags] = {0};
			flags[sizeof(flags) - 1] = 0x80;
			[rip setErrorFlags:flags forSectorRange:[SectorRange sectorRangeWithFirstSector:100 lastSector:101]];
			assert(![rip sectorHasError:100] && [rip sectorHasError:101]);
		}
		@finally {
			unlink(path);
		}
	}
	return 0;
}
