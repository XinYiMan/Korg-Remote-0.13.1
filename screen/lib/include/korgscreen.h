/* KorgScreenLibrary - C ABI (libkorgscreen). See docs/API.md.
 *
 * All functions are cdecl and never throw. Functions returning int
 * return KS_OK (0) or a negative KS_E_* code; ks_last_error() returns the
 * message of the last error of the calling thread.
 *
 * Images are BGRA32 (bytes B,G,R,A in memory, alpha 255).
 * Buffers produced by the source are complete messages: transport them
 * unchanged, in order, and pass them to ks_receiver_apply(). */
#ifndef KORGSCREEN_H
#define KORGSCREEN_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define KS_OK                  0
#define KS_E_FAILED           -1
#define KS_E_INVALID_ARG      -2
#define KS_E_NOT_AVAILABLE    -3
#define KS_E_BUFFER_TOO_SMALL -4
#define KS_E_TIMEOUT          -5

/* pixel formats (ks_source_push_frame) */
#define KS_PIXEL_BGRA32 1
#define KS_PIXEL_RGBA32 2   /* Android RGBA_8888 */
#define KS_PIXEL_BGR24  3
#define KS_PIXEL_RGB24  4

/* codecs */
#define KS_CODEC_RAW  0
#define KS_CODEC_ZLIB 1
#define KS_CODEC_ZSTD 2
#define KS_CODEC_PNG  3
#define KS_CODEC_JPEG 4

/* ks_receiver_apply results */
#define KS_APPLY_APPLIED         0
#define KS_APPLY_FRAME_COMPLETED 1
#define KS_APPLY_CONFIG_APPLIED  2
#define KS_APPLY_DUPLICATE       3
#define KS_APPLY_IGNORED         4
#define KS_APPLY_NEED_KEY_FRAME  5  /* ask the source: ks_source_force_full_frame */
#define KS_APPLY_INVALID         6

/* ks_receiver_state */
#define KS_STATE_NO_CONFIG          0
#define KS_STATE_WAITING_KEY_FRAME  1
#define KS_STATE_RECEIVING_KEY_FRAME 2
#define KS_STATE_SYNCHRONIZED       3
#define KS_STATE_DESYNCHRONIZED     4

typedef struct ks_monitor_info {
    uint32_t monitor_id;      /* stable, non-zero */
    int32_t  x, y;            /* virtual desktop position (may be negative) */
    int32_t  width, height;   /* pixels */
    int32_t  bits_per_pixel;
    int32_t  primary;         /* 0/1 */
    int32_t  orientation;     /* 0,1,2,3 = 0,90,180,270 degrees */
    double   scale_factor;    /* 1.0 if unknown */
    char     name[64];        /* UTF-8, NUL terminated */
} ks_monitor_info;

typedef struct ks_source_stats {
    double   capture_fps, processed_fps;
    uint64_t frames_captured, frames_processed, frames_dropped, key_frames;
    int32_t  total_tiles, modified_tiles;
    double   modified_percent, compression_ratio;
    int64_t  last_frame_encoded_bytes;
    uint64_t total_encoded_bytes;
    double   capture_ms, diff_ms, encode_ms;
    int32_t  queued_packets;
} ks_source_stats;

typedef void ks_source;
typedef void ks_receiver;
typedef void ks_packet;

const char *ks_version(void);
const char *ks_last_error(void);
int ks_platform_description(char *buf, int32_t size);

/* ---- source ----
 * backend: NULL or "" = best native backend of this OS; "push" = frames
 * supplied by the caller (Android/macOS/Wayland bridges); or a name
 * ("x11", "gdi"). monitors/count are required for "push" only. */
int  ks_source_create(const char *backend, const ks_monitor_info *monitors, int32_t count,
                      ks_source **out_source);
void ks_source_destroy(ks_source *source);
int  ks_source_push_frame(ks_source *source, uint32_t monitor_id, const void *data,
                          int32_t width, int32_t height, int32_t stride, int32_t pixel_format);
int  ks_source_start(ks_source *source);              /* capture + processing threads */
int  ks_source_stop(ks_source *source);
int  ks_source_pause(ks_source *source, int32_t paused);
int  ks_source_capture_once(ks_source *source);       /* synchronous; 1 = frame emitted */
int  ks_source_set_frame_rate(ks_source *source, double fps);
int  ks_source_set_tile_size(ks_source *source, int32_t width, int32_t height);
int  ks_source_set_quality(ks_source *source, int32_t quality);   /* 1..100, lossy codecs */
int  ks_source_set_codec(ks_source *source, int32_t codec, int32_t level);
int  ks_source_select_monitor(ks_source *source, uint32_t monitor_id); /* 0 = all */
int  ks_source_force_full_frame(ks_source *source);
int  ks_source_resend_configuration(ks_source *source);
int  ks_source_monitor_count(ks_source *source);
int  ks_source_get_monitor(ks_source *source, int32_t index, ks_monitor_info *out_info);
/* KS_OK: out_data and out_size are valid until ks_packet_release; KS_E_TIMEOUT: none */
int  ks_source_next_update(ks_source *source, uint32_t timeout_ms, ks_packet **out_packet,
                           const uint8_t **out_data, int32_t *out_size);
void ks_packet_release(ks_source *source, ks_packet *packet);
int  ks_source_get_stats(ks_source *source, ks_source_stats *out_stats);

/* ---- receiver ---- */
int  ks_receiver_create(int32_t decoder_threads /* -1 auto */, ks_receiver **out_receiver);
void ks_receiver_destroy(ks_receiver *receiver);
int  ks_receiver_apply(ks_receiver *receiver, const void *data, int32_t size);
int  ks_receiver_state(ks_receiver *receiver);
int  ks_receiver_need_key_frame(ks_receiver *receiver);
int  ks_receiver_reset(ks_receiver *receiver);
int  ks_receiver_monitor_count(ks_receiver *receiver);
int  ks_receiver_get_monitor(ks_receiver *receiver, int32_t index, ks_monitor_info *out_info);
int  ks_receiver_get_monitor_image(ks_receiver *receiver, uint32_t monitor_id, void *dst,
                                   int32_t dst_stride, int64_t dst_size);
int  ks_receiver_get_virtual_bounds(ks_receiver *receiver, int32_t *x, int32_t *y,
                                    int32_t *width, int32_t *height);
int  ks_receiver_get_virtual_image(ks_receiver *receiver, void *dst, int32_t dst_stride,
                                   int64_t dst_size);

#ifdef __cplusplus
}
#endif
#endif
