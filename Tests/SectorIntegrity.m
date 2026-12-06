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
