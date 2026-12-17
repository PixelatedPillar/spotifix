// Silent, local footage for interactive Player scenes. The shader sees a
// texture, never a file path. Only a user pick can replace an existing clip.
#import "SGShaderPort.h"
#import "Core/SGCore.h"
#import "Core/SGFileHash.h"
#import "Settings/SGPageStyle.h"
#import <AVFoundation/AVFoundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

NSNotificationName const SGPortSceneVideoChanged = @"SGPortSceneVideoChanged";

static NSURL *destination(SGPortShader *shader) {
    if (!shader.usesSceneVideo) return nil;
    NSURL *root = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSString *key = SGDataSHA256([shader.identifier dataUsingEncoding:NSUTF8StringEncoding]);
    return [[root URLByAppendingPathComponent:@"CloverMovies" isDirectory:YES]
        URLByAppendingPathComponent:[key stringByAppendingPathExtension:@"mov"]];
}

NSURL *SGPortSceneVideoURL(SGPortShader *shader) {
    NSURL *url = destination(shader);
    return [url checkResourceIsReachableAndReturnError:nil] ? url : nil;
}

static void changed(SGPortShader *shader) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGPortSceneVideoChanged object:shader];
}

// Keep the original frame timing and quality of ready-to-play loops. Both
// export paths use the video-only composition, so neither copies source audio.
static BOOL canPassThrough(AVAssetTrack *video) {
    CGSize size = video.naturalSize;
    float fps = video.nominalFrameRate;
    NSArray *formats = video.formatDescriptions;
    if (formats.count != 1) return NO;
    CMFormatDescriptionRef format = (__bridge CMFormatDescriptionRef)formats.firstObject;
    return video.playable && CGAffineTransformIsIdentity(video.preferredTransform) &&
        size.width > 0 && size.width <= 1280 && size.height > 0 && size.height <= 720 &&
        fps > 0 && fps <= 30 && CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_H264;
}

static void problem(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.clover.video", @"Choose scene video")
        message:SGL(@"settings.clover.video_error", @"Couldn’t save the clip. Choose a playable MP4 or MOV up to 30 seconds and 100 MB.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.done", @"Done") style:UIAlertActionStyleDefault handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

@interface SGScenePicker : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, strong) SGPortShader *shader;
@end
static SGScenePicker *activePicker;

@implementation SGScenePicker
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    activePicker = nil;
}

- (void)finish:(BOOL)ok {
    dispatch_async(dispatch_get_main_queue(), ^{
        activePicker = nil;
        if (ok) changed(self.shader);
        else problem();
    });
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *input = urls.firstObject, *output = destination(self.shader);
    NSNumber *bytes = nil;
    if (!input.isFileURL || !output || ![input getResourceValue:&bytes forKey:NSURLFileSizeKey error:nil] ||
        !bytes.unsignedLongLongValue || bytes.unsignedLongLongValue > 100000000) { [self finish:NO]; return; }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:input options:nil];
    [asset loadTracksWithMediaType:AVMediaTypeVideo completionHandler:^(NSArray<AVAssetTrack *> *tracks, NSError *error) {
        AVAssetTrack *video = tracks.firstObject;
        if (!video) { [self finish:NO]; return; }
        double duration = CMTimeGetSeconds(video.timeRange.duration);
        AVMutableComposition *movie = [AVMutableComposition composition];
        AVMutableCompositionTrack *track = [movie addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
        if (!isfinite(duration) || duration < .1 || duration > 30.05 ||
            ![track insertTimeRange:video.timeRange ofTrack:video atTime:kCMTimeZero error:nil]) { [self finish:NO]; return; }
        track.preferredTransform = video.preferredTransform;
        NSFileManager *files = NSFileManager.defaultManager;
        NSURL *dir = output.URLByDeletingLastPathComponent;
        if (![files createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil]) { [self finish:NO]; return; }
        [dir setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
        NSURL *stage = [dir URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"mov"]];
        AVAssetExportSession *exporter = nil;
        if (canPassThrough(video))
            exporter = [[AVAssetExportSession alloc] initWithAsset:movie presetName:AVAssetExportPresetPassthrough];
        if (![exporter.supportedFileTypes containsObject:AVFileTypeQuickTimeMovie])
            exporter = [[AVAssetExportSession alloc] initWithAsset:movie presetName:AVAssetExportPreset1280x720];
        if (![exporter.supportedFileTypes containsObject:AVFileTypeQuickTimeMovie]) { [self finish:NO]; return; }
        exporter.outputURL = stage;
        exporter.outputFileType = AVFileTypeQuickTimeMovie;
        if (!CGAffineTransformIsIdentity(video.preferredTransform))
            exporter.videoComposition = [AVVideoComposition videoCompositionWithPropertiesOfAsset:movie];
        [exporter exportAsynchronouslyWithCompletionHandler:^{
            BOOL saved = exporter.status == AVAssetExportSessionStatusCompleted &&
                rename(stage.fileSystemRepresentation, output.fileSystemRepresentation) == 0;
            if (!saved) [files removeItemAtURL:stage error:nil];
            [self finish:saved];
        }];
    }];
}
@end

void SGPortChooseSceneVideo(SGPortShader *shader) {
    if (activePicker || !shader.usesSceneVideo) return;
    UIViewController *host = SGTopController();
    if (!host || host.presentedViewController) return;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeMPEG4Movie, UTTypeQuickTimeMovie] asCopy:YES];
    activePicker = [SGScenePicker new];
    activePicker.shader = shader;
    picker.delegate = activePicker;
    [host presentViewController:picker animated:YES completion:nil];
}

void SGPortRemoveSceneVideo(SGPortShader *shader) {
    NSURL *url = SGPortSceneVideoURL(shader);
    if (!url || activePicker) return;
    if ([NSFileManager.defaultManager removeItemAtURL:url error:nil]) changed(shader);
    else problem();
}
