#import "NRCarPlayDecoder.h"
#include <libavcodec/avcodec.h>
#include <libswscale/swscale.h>
#include <libavutil/mem.h>

@implementation NRCarPlayDecoder {
    AVCodecParserContext *_parser;
    AVCodecContext *_decoder;
    AVFrame *_frame;
    struct SwsContext *_scale;
    size_t _bytesWithoutFrame;
    int _maximumWidth, _maximumHeight;
}

- (instancetype)initWithHEVC:(BOOL)hevc {
    return [self initWithHEVC:hevc maximumWidth:240 maximumHeight:286];
}
- (instancetype)initWithHEVC:(BOOL)hevc maximumWidth:(int)width maximumHeight:(int)height {
    if (!(self = [super init])) return nil;
    enum AVCodecID codecID = hevc ? AV_CODEC_ID_HEVC : AV_CODEC_ID_H264;
    const AVCodec *codec = avcodec_find_decoder(codecID);
    if (!codec) return nil;
    _parser = av_parser_init(codecID);
    _decoder = avcodec_alloc_context3(codec);
    _frame = av_frame_alloc();
    if (!_parser || !_decoder || !_frame) return nil;
    _maximumWidth = MAX(1, MIN(width, 960));
    _maximumHeight = MAX(1, MIN(height, 1280));
    _decoder->thread_count = 1;
    _decoder->thread_type = FF_THREAD_SLICE;
    _decoder->max_pixels = 4096 * 2160;
    return avcodec_open2(_decoder, codec, NULL) < 0 ? nil : self;
}

- (CGImageRef)previewImage CF_RETURNS_RETAINED {
    if (_frame->width < 1 || _frame->height < 1) return NULL;
    double scale = MIN((double)_maximumWidth / _frame->width, (double)_maximumHeight / _frame->height);
    int width = MAX(1, (int)(_frame->width * scale));
    int height = MAX(1, (int)(_frame->height * scale));
    _scale = sws_getCachedContext(_scale, _frame->width, _frame->height, _frame->format,
        width, height, AV_PIX_FMT_RGBA, SWS_BILINEAR, NULL, NULL, NULL);
    if (!_scale) return NULL;
    int stride = (width * 4 + 31) & ~31;
    NSMutableData *rgba = [NSMutableData dataWithLength:stride * height + 64];
    uint8_t *output[] = { rgba.mutableBytes, NULL, NULL, NULL };
    int strides[] = { stride, 0, 0, 0 };
    if (sws_scale(_scale, (const uint8_t *const *)_frame->data, _frame->linesize,
                  0, _frame->height, output, strides) <= 0) return NULL;
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)rgba);
    if (!provider) return NULL;
    CGColorSpaceRef color = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(width, height, 8, 32, stride, color,
        kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big, provider, NULL, true, kCGRenderingIntentDefault);
    CGColorSpaceRelease(color);
    CGDataProviderRelease(provider);
    return image;
}

- (CGImageRef)decodeAccessUnit:(NSData *)unit {
    if (unit.length < 1 || unit.length > 4 * 1024 * 1024) return NULL;
    AVPacket *packet = av_packet_alloc();
    if (!packet) return NULL;
    CGImageRef latest = NULL;
    if (av_new_packet(packet, (int)unit.length) == 0) {
        memcpy(packet->data, unit.bytes, unit.length);
        if (avcodec_send_packet(_decoder, packet) >= 0) {
            while (avcodec_receive_frame(_decoder, _frame) == 0) {
                if (latest) CGImageRelease(latest);
                latest = [self previewImage];
                av_frame_unref(_frame);
            }
        }
    }
    av_packet_free(&packet);
    return latest;
}

- (CGImageRef)decodeChunk:(NSData *)chunk {
    if (!_parser || chunk.length == 0 || chunk.length > 4 * 1024 * 1024) return NULL;
    uint8_t *input = av_mallocz(chunk.length + AV_INPUT_BUFFER_PADDING_SIZE);
    if (!input) return NULL;
    memcpy(input, chunk.bytes, chunk.length);
    CGImageRef latest = NULL;
    int offset = 0;
    while (offset < chunk.length) {
        AVPacket packet = {0};
        int consumed = av_parser_parse2(_parser, _decoder, &packet.data, &packet.size,
            input + offset, (int)chunk.length - offset, AV_NOPTS_VALUE, AV_NOPTS_VALUE, 0);
        if (consumed < 0 || (consumed == 0 && packet.size == 0)) break;
        offset += consumed;
        _bytesWithoutFrame += consumed;
        if (packet.size == 0) {
            if (_bytesWithoutFrame > 4 * 1024 * 1024) {
                enum AVCodecID codecID = _decoder->codec_id;
                av_parser_close(_parser);
                _parser = av_parser_init(codecID);
                _bytesWithoutFrame = 0;
                avcodec_flush_buffers(_decoder);
                break;
            }
            continue;
        }
        _bytesWithoutFrame = 0;
        if (avcodec_send_packet(_decoder, &packet) >= 0) {
            while (avcodec_receive_frame(_decoder, _frame) == 0) {
                if (latest) CGImageRelease(latest);
                latest = [self previewImage];
                av_frame_unref(_frame);
            }
        }
    }
    av_free(input);
    return latest;
}

- (void)dealloc {
    if (_parser) av_parser_close(_parser);
    avcodec_free_context(&_decoder);
    av_frame_free(&_frame);
    sws_freeContext(_scale);
}
@end
