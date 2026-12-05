#import "NRMPEGEncoder.h"
#include <libavcodec/avcodec.h>
#include <libswscale/swscale.h>
@implementation NRMPEGEncoder {
    AVCodecContext *_codec;
    AVFrame *_frame;
    AVPacket *_packet;
    struct SwsContext *_sws;
    uint8_t *_rgba;
    CGContextRef _context;
    int64_t _pts;
}
- (instancetype)initWithFPS:(int)fps bitRate:(int)bitRate {
    if (!(self = [super init])) return nil;
    const AVCodec *codec = avcodec_find_encoder(AV_CODEC_ID_MPEG2VIDEO);
    if (!codec || !(_codec = avcodec_alloc_context3(codec))) return nil;
    _codec->width = 240; _codec->height = 320;
    // MPEG-2 supports standard frame rates. Render at a lower cadence if needed;
    // encode with a valid 25 fps timebase, no B frames, bounded GOP.
    _codec->time_base = (AVRational){1, 25};
    _codec->framerate = (AVRational){25, 1};
    _codec->pix_fmt = AV_PIX_FMT_YUV420P;
    _codec->bit_rate = MAX(64000, MIN(bitRate, 512000));
    _codec->gop_size = MAX(1, fps); _codec->max_b_frames = 0;
    _codec->thread_count = 1;
    if (avcodec_open2(_codec, codec, NULL) < 0) return nil;
    _frame = av_frame_alloc(); _packet = av_packet_alloc();
    if (!_frame || !_packet) return nil;
    _frame->format = _codec->pix_fmt; _frame->width = 240; _frame->height = 320;
    if (av_frame_get_buffer(_frame, 32) < 0) return nil;
    _sws = sws_getContext(240,320,AV_PIX_FMT_RGBA,240,320,AV_PIX_FMT_YUV420P,SWS_BICUBIC | SWS_ACCURATE_RND,NULL,NULL,NULL);
    _rgba = calloc(240 * 320, 4);
    if (!_sws || !_rgba) return nil;
    CGColorSpaceRef color = CGColorSpaceCreateDeviceRGB();
    _context = CGBitmapContextCreate(_rgba, 240, 320, 8, 240 * 4, color,
                                      kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(color);
    if (!_context) return nil;
    CGContextSetInterpolationQuality(_context, kCGInterpolationHigh);
    CGContextSetBlendMode(_context, kCGBlendModeCopy);
    return self;
}
- (NSData *)encodeImage:(CGImageRef)image keyframe:(BOOL *)keyframe error:(NSError **)error {
    if (keyframe) *keyframe = NO;
    CGContextDrawImage(_context, CGRectMake(0, 0, 240, 320), image);
    int ret = av_frame_make_writable(_frame);
    if (ret >= 0) {
        const uint8_t *planes[] = {_rgba}; int strides[] = {240*4};
        sws_scale(_sws,planes,strides,0,320,_frame->data,_frame->linesize);
        _frame->pts = _pts++;
        ret = avcodec_send_frame(_codec,_frame);
    }
    if (ret >= 0) ret = avcodec_receive_packet(_codec,_packet);
    if (ret == AVERROR(EAGAIN)) return [NSData data];
    if (ret < 0) {
        if (error) *error = [NSError errorWithDomain:@"NineRide.Encoder" code:ret userInfo:@{NSLocalizedDescriptionKey:@"MPEG-2 编码失败"}];
        return nil;
    }
    NSData *data = [NSData dataWithBytes:_packet->data length:_packet->size];
    if (keyframe) *keyframe = (_packet->flags & AV_PKT_FLAG_KEY) != 0;
    av_packet_unref(_packet); return data;
}
- (void)dealloc {
    if (_sws) sws_freeContext(_sws);
    av_packet_free(&_packet); av_frame_free(&_frame); avcodec_free_context(&_codec);
    if (_context) CGContextRelease(_context);
    free(_rgba);
}
@end
