#import <AVFoundation/AVFoundation.h>
#import <Speech/Speech.h>

NS_ASSUME_NONNULL_BEGIN

/// Audio-thread and format failures throw Objective-C exceptions. Swift cannot catch those,
/// so the microphone tap and recognition task are started here.

AVAudioInputNode * _Nullable GTAudioInputNode(AVAudioEngine *engine,
                                              NSString * _Nullable __autoreleasing * _Nullable failure);

BOOL GTInstallMicrophoneTap(AVAudioNode *node,
                            AVAudioFormat *format,
                            void (^handler)(AVAudioPCMBuffer *buffer),
                            NSString * _Nullable __autoreleasing * _Nullable failure);

void GTRemoveMicrophoneTap(AVAudioEngine *engine);

SFSpeechRecognitionTask * _Nullable GTStartRecognition(SFSpeechRecognizer *recognizer,
                                                       SFSpeechAudioBufferRecognitionRequest *request,
                                                       void (^handler)(NSString * _Nullable text, BOOL finished, BOOL failed),
                                                       NSString * _Nullable __autoreleasing * _Nullable failure);

NS_ASSUME_NONNULL_END
