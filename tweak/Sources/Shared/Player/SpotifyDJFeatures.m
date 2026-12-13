#import "DJQueue.h"

// Production always uses the lightweight queue observer for Spotifix's own DJ.
// The upstream queue harness supplies its own implementation to exercise the other path.
BOOL SGSpotifyDJFeatures(void) { return NO; }
