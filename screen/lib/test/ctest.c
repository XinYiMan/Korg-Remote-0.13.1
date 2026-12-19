/* C ABI test: push backend (as used by Android/macOS bridges) -> receiver.
 * Pushes RGBA frames, transports buffers in memory, verifies that the
 * reconstructed image equals the pushed one pixel by pixel. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "korgscreen.h"

#define W 333
#define H 217

int main(void) {
    ks_monitor_info mon; memset(&mon, 0, sizeof mon);
    mon.monitor_id = 42; mon.x = -W; mon.y = 0; mon.width = W; mon.height = H;
    mon.primary = 1; mon.scale_factor = 1.0; strcpy(mon.name, "android-display");
    ks_source *src; ks_receiver *rcv;
    printf("korgscreen %s\n", ks_version());
    if (ks_source_create("push", &mon, 1, &src) != KS_OK) { printf("create: %s\n", ks_last_error()); return 1; }
    if (ks_receiver_create(0, &rcv) != KS_OK) { printf("receiver: %s\n", ks_last_error()); return 1; }
    uint8_t *rgba = malloc(W * H * 4), *out = malloc(W * H * 4);
    int frame, errors = 0, x, y;
    for (frame = 0; frame < 20; frame++) {
        for (y = 0; y < H; y++) for (x = 0; x < W; x++) {
            uint8_t *p = rgba + (y * W + x) * 4;
            int moving = (x > frame * 10 && x < frame * 10 + 40 && y > 50 && y < 90);
            p[0] = moving ? 255 : (uint8_t)x;   /* R */
            p[1] = (uint8_t)y;                    /* G */
            p[2] = (uint8_t)(frame * 3);          /* B */
            p[3] = 0;                             /* alpha ignored */
        }
        if (ks_source_push_frame(src, 42, rgba, W, H, W * 4, KS_PIXEL_RGBA32) != KS_OK) { printf("push: %s\n", ks_last_error()); return 1; }
        if (ks_source_capture_once(src) < 0) { printf("capture: %s\n", ks_last_error()); return 1; }
        ks_packet *pk; const uint8_t *data; int32_t size;
        while (ks_source_next_update(src, 0, &pk, &data, &size) == KS_OK) {
            int r = ks_receiver_apply(rcv, data, size);
            if (r == KS_APPLY_INVALID || r == KS_APPLY_NEED_KEY_FRAME) { printf("apply %d: %s\n", r, ks_last_error()); errors++; }
            ks_packet_release(src, pk);
        }
        if (ks_receiver_get_monitor_image(rcv, 42, out, W * 4, (int64_t)W * H * 4) != KS_OK) { printf("image: %s\n", ks_last_error()); return 1; }
        for (y = 0; y < H; y++) for (x = 0; x < W; x++) {
            uint8_t *s = rgba + (y * W + x) * 4, *d = out + (y * W + x) * 4;
            if (d[0] != s[2] || d[1] != s[1] || d[2] != s[0] || d[3] != 255) { errors++; goto next; }
        }
    next:;
    }
    ks_source_stats st; ks_source_get_stats(src, &st);
    int32_t vx, vy, vw, vh; ks_receiver_get_virtual_bounds(rcv, &vx, &vy, &vw, &vh);
    printf("frames=%llu key=%llu ratio=%.1f virtual=(%d,%d %dx%d) state=%d errors=%d\n",
           (unsigned long long)st.frames_processed, (unsigned long long)st.key_frames,
           st.compression_ratio, vx, vy, vw, vh, ks_receiver_state(rcv), errors);
    ks_receiver_destroy(rcv); ks_source_destroy(src); free(rgba); free(out);
    return errors ? 1 : 0;
}
