// The game's view: an OpenGL view that runs the host layer 60 times a
// second, reads the controller and keyboard, and plays the sound. The Swift
// app wraps one of these; everything about the emulator goes through here.
#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

// The NUON buttons, in the order mappings are given.
typedef NS_ENUM(NSInteger, NagoriNuonButton) {
    NagoriNuonUp, NagoriNuonDown, NagoriNuonLeft, NagoriNuonRight,
    NagoriNuonA, NagoriNuonB, NagoriNuonStart, NagoriNuonNuon,
    NagoriNuonL, NagoriNuonR,
    NagoriNuonCUp, NagoriNuonCLeft, NagoriNuonCDown, NagoriNuonCRight,
    NagoriNuonButtonCount
};

// What a game controller has to offer, in the order mappings name them.
typedef NS_ENUM(NSInteger, NagoriPadElement) {
    NagoriPadDpadUp, NagoriPadDpadDown, NagoriPadDpadLeft, NagoriPadDpadRight,
    NagoriPadSouth, NagoriPadEast, NagoriPadWest, NagoriPadNorth,   // cross, circle, square, triangle on a DualSense
    NagoriPadL1, NagoriPadR1, NagoriPadL2, NagoriPadR2,
    NagoriPadMenu, NagoriPadOptions, NagoriPadL3, NagoriPadR3,
    NagoriPadElementCount
};

@interface NagoriGameView : NSOpenGLView

// Loads the emulator core. Once per run of the app.
+ (BOOL)startCoreAt:(NSString *)corePath systemDirectory:(NSString *)systemDirectory saveDirectory:(NSString *)saveDirectory;
// A core option, by the core's own name. Takes effect on the next frame.
+ (void)setOption:(NSString *)key value:(NSString *)value;
// For each NUON button, the controller element (NagoriPadElement) or key code that presses it; -1 for none.
+ (void)setPadMapping:(NSArray<NSNumber *> *)elements;
+ (void)setKeyMapping:(NSArray<NSNumber *> *)keyCodes;
// The controller element being pressed right now, or -1. For the remapping screen.
+ (NSInteger)pressedPadElement;
+ (nullable NSString *)controllerName;
// YES: the picture fills the view, whatever its shape. NO (the default): 4:3 with black bars.
+ (void)setStretchToFill:(BOOL)stretch;
// With stretching on: YES keeps the picture to 16:9 in full screen, with black bars on a wider display.
+ (void)setStretchOnlyTo16by9InFullScreen:(BOOL)limit;
// YES (the default): the left stick turns the claw.
+ (void)setStickSteers:(BOOL)steer;
// YES: the analogue triggers turn the claw, left trigger one way and right
// the other, faster the harder they are squeezed. They then stop pressing
// whatever buttons they are mapped to.
+ (void)setTriggersSteer:(BOOL)steer;
// YES: the game's frame rate is shown, white on black, in the top right corner.
+ (void)setShowsFrameRate:(BOOL)show;
// YES: the corner of every frame is read back for cornerSummary. For tests
// only: it makes the app wait for the graphics processor each frame.
+ (void)setReadsCorner:(BOOL)read;
// What the top right corner of the screen holds, for tests: "<white> white, <black> black of <n>".
+ (NSString *)cornerSummary;
// The size the picture was last drawn at, in pixels. For tests.
+ (NSSize)pictureSize;

- (instancetype)initWithFrame:(NSRect)frame;
- (BOOL)loadGame:(NSString *)path;
- (void)stopGame;
@property (nonatomic) BOOL paused;

@end

NS_ASSUME_NONNULL_END
