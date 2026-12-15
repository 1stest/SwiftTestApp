#import "SpeechEngineBridge.h"

AVAudioInputNode * _Nullable GTAudioInputNode(AVAudioEngine *engine,
                                              NSString * _Nullable __autoreleasing * _Nullable failure) {
    @try {
        return engine.inputNode;
    } @catch (NSException *exception) {
        if (failure) {
            *failure = exception.reason ?: exception.name;
        }
        return nil;
    }
}

BOOL GTInstallMicrophoneTap(AVAudioNode *node,
                            AVAudioFormat *format,
                            void (^handler)(AVAudioPCMBuffer *buffer),
                            NSString * _Nullable __autoreleasing * _Nullable failure) {
    @try {
        [node installTapOnBus:0 bufferSize:1024 format:format block:^(AVAudioPCMBuffer *buffer, AVAudioTime *time) {
            handler(buffer);
        }];
        return YES;
    } @catch (NSException *exception) {
        if (failure) {
            *failure = exception.reason ?: exception.name;
        }
        return NO;
    }
}

void GTRemoveMicrophoneTap(AVAudioEngine *engine) {
    @try {
        [engine.inputNode removeTapOnBus:0];
    } @catch (NSException *exception) {
    }
}

SFSpeechRecognitionTask * _Nullable GTStartRecognition(SFSpeechRecognizer *recognizer,
                                                       SFSpeechAudioBufferRecognitionRequest *request,
                                                       void (^handler)(NSString * _Nullable text, BOOL finished, BOOL failed),
                                                       NSString * _Nullable __autoreleasing * _Nullable failure) {
    @try {
        return [recognizer recognitionTaskWithRequest:request resultHandler:^(SFSpeechRecognitionResult *result, NSError *error) {
            NSString *text = result.bestTranscription.formattedString;
            BOOL finished = result.isFinal || error != nil;
            handler(text, finished, error != nil);
        }];
    } @catch (NSException *exception) {
        if (failure) {
            *failure = exception.reason ?: exception.name;
        }
        return nil;
    }
}
