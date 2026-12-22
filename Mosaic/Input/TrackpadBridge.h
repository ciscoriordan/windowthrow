#ifndef MosaicTrackpadBridge_h
#define MosaicTrackpadBridge_h
#include <stdint.h>

typedef void (*MosaicFrameCallback)(uint64_t device, int32_t fingers, uint64_t contacts,
                                    double x, double y, double radius, double timestamp);

// The callback runs on the main queue. A negative device count means the framework is unavailable.
int MosaicRefreshTrackpads(MosaicFrameCallback callback);
void MosaicStopTrackpads(void);
#endif
