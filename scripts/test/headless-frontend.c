// Minimal headless libretro frontend for testing the mkxp-z core without RetroArch, a window or a GPU.
// OpenGL comes from Mesa (llvmpipe) through EGL's surfaceless platform; the core renders into our FBO.
//
// usage: headless-frontend <core.so> <game path> <out dir> <frames>
// Environment:
//   RH_SYSTEM   system directory (default <out dir>/system)       RH_SAVES  save directory (default <out dir>/saves)
//   RH_SHOTS    comma-separated frame numbers to save as <out dir>/frame-NNNNN.png (the last frame is always saved)
//   RH_INPUT    scripted RetroPad presses on port 1: "frame:button[:frames],..." e.g. "120:start,200:a:10"
//               buttons: b y select start up down left right a x l r l2 r2 l3 r3
//   RH_KEYS     scripted keyboard presses: "frame:keycode[:frames],..." (libretro RETROK_* numbers)
//   RH_OPTS     core option overrides: "key=value;key=value"
//   RH_DEBUG    if set, also print the core's debug-level log lines
#define _GNU_SOURCE
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GL/gl.h>
#include <dlfcn.h>
#include <errno.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include "libretro.h"

#ifndef GL_FRAMEBUFFER
#define GL_FRAMEBUFFER 0x8D40
#define GL_RENDERBUFFER 0x8D41
#define GL_COLOR_ATTACHMENT0 0x8CE0
#define GL_DEPTH_STENCIL_ATTACHMENT 0x821A
#define GL_DEPTH24_STENCIL8 0x88F0
#define GL_FRAMEBUFFER_COMPLETE 0x8CD5
#endif

static void (*p_glGenFramebuffers)(GLsizei, GLuint *);
static void (*p_glBindFramebuffer)(GLenum, GLuint);
static void (*p_glFramebufferTexture2D)(GLenum, GLenum, GLenum, GLuint, GLint);
static void (*p_glGenRenderbuffers)(GLsizei, GLuint *);
static void (*p_glBindRenderbuffer)(GLenum, GLuint);
static void (*p_glRenderbufferStorage)(GLenum, GLenum, GLsizei, GLsizei);
static void (*p_glFramebufferRenderbuffer)(GLenum, GLenum, GLenum, GLuint);
static GLenum (*p_glCheckFramebufferStatus)(GLenum);
static void (*p_glGenTextures)(GLsizei, GLuint *);
static void (*p_glBindTexture)(GLenum, GLuint);
static void (*p_glTexImage2D)(GLenum, GLint, GLint, GLsizei, GLsizei, GLint, GLenum, GLenum, const void *);
static void (*p_glReadPixels)(GLint, GLint, GLsizei, GLsizei, GLenum, GLenum, void *);
static void (*p_glPixelStorei)(GLenum, GLint);
static const GLubyte *(*p_glGetString)(GLenum);
static void (*p_glFinish)(void);

static const char *out_dir;
static char system_dir[4096], save_dir[4096];
static struct retro_hw_render_callback hw;
static GLuint fbo;
static unsigned frame_no;
static unsigned last_w, last_h;
static int want_shot;
static int debug_log;

// ---------- core options ----------
#define MAX_OPTS 1024
static struct { char *key; char *value; } opts[MAX_OPTS];
static int n_opts;

static void opt_set(const char *key, const char *value) {
    for (int i = 0; i < n_opts; ++i)
        if (!strcmp(opts[i].key, key)) { free(opts[i].value); opts[i].value = strdup(value); return; }
    if (n_opts < MAX_OPTS) { opts[n_opts].key = strdup(key); opts[n_opts].value = strdup(value); ++n_opts; }
}
static const char *opt_get(const char *key) {
    for (int i = 0; i < n_opts; ++i) if (!strcmp(opts[i].key, key)) return opts[i].value;
    return NULL;
}
static void apply_opt_overrides(void) {
    const char *s = getenv("RH_OPTS");
    if (!s) return;
    char *copy = strdup(s), *save = NULL;
    for (char *tok = strtok_r(copy, ";", &save); tok; tok = strtok_r(NULL, ";", &save)) {
        char *eq = strchr(tok, '=');
        if (!eq) continue;
        *eq = 0;
        opt_set(tok, eq + 1);
    }
    free(copy);
}

// ---------- scripted input ----------
struct press { unsigned frame, dur; int id; };
static struct press pad_presses[256], key_presses[256];
static int n_pad, n_key;

static int pad_id(const char *name) {
    static const char *names[] = {"b", "y", "select", "start", "up", "down", "left", "right", "a", "x", "l", "r", "l2", "r2", "l3", "r3"};
    for (int i = 0; i < 16; ++i) if (!strcmp(names[i], name)) return i;
    return -1;
}
static void parse_presses(const char *env, struct press *out, int *n, int keyboard) {
    const char *s = getenv(env);
    if (!s) return;
    char *copy = strdup(s), *save = NULL;
    for (char *tok = strtok_r(copy, ",", &save); tok && *n < 256; tok = strtok_r(NULL, ",", &save)) {
        char name[64] = {0};
        unsigned frame = 0, dur = 6;
        if (sscanf(tok, "%u:%63[^:]:%u", &frame, name, &dur) < 2) continue;
        int id = keyboard ? atoi(name) : pad_id(name);
        if (id < 0) { fprintf(stderr, "[rh] unknown button %s\n", name); continue; }
        out[(*n)++] = (struct press){frame, dur, id};
    }
    free(copy);
}
static int is_pressed(struct press *p, int n, int id) {
    for (int i = 0; i < n; ++i)
        if (p[i].id == id && frame_no >= p[i].frame && frame_no < p[i].frame + p[i].dur) return 1;
    return 0;
}

// ---------- PNG writer (stored deflate, no compression) ----------
static uint32_t crc_table[256];
static void crc_init(void) {
    for (uint32_t n = 0; n < 256; ++n) {
        uint32_t c = n;
        for (int k = 0; k < 8; ++k) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
        crc_table[n] = c;
    }
}
static uint32_t crc_update(uint32_t c, const uint8_t *buf, size_t len) {
    for (size_t i = 0; i < len; ++i) c = crc_table[(c ^ buf[i]) & 0xff] ^ (c >> 8);
    return c;
}
static void put32(FILE *f, uint32_t v) { uint8_t b[4] = {v >> 24, v >> 16, v >> 8, v}; fwrite(b, 1, 4, f); }
static void chunk(FILE *f, const char *type, const uint8_t *data, size_t len) {
    put32(f, (uint32_t)len);
    fwrite(type, 1, 4, f);
    if (len) fwrite(data, 1, len, f);
    uint32_t c = crc_update(0xffffffffu, (const uint8_t *)type, 4);
    c = crc_update(c, data, len);
    put32(f, c ^ 0xffffffffu);
}
static void write_png(const char *path, const uint8_t *rgba, unsigned w, unsigned h) {
    size_t raw_len = (size_t)h * (1 + w * 3);
    uint8_t *raw = malloc(raw_len);
    for (unsigned y = 0; y < h; ++y) {
        uint8_t *row = raw + (size_t)y * (1 + w * 3);
        row[0] = 0;
        for (unsigned x = 0; x < w; ++x) memcpy(row + 1 + x * 3, rgba + ((size_t)y * w + x) * 4, 3);
    }
    size_t blocks = (raw_len + 65534) / 65535;
    size_t z_len = 2 + raw_len + blocks * 5 + 4;
    uint8_t *z = malloc(z_len), *p = z;
    *p++ = 0x78; *p++ = 0x01;
    uint32_t a = 1, b = 0;
    for (size_t off = 0; off < raw_len; off += 65535) {
        size_t n = raw_len - off < 65535 ? raw_len - off : 65535;
        *p++ = off + n >= raw_len;
        *p++ = n & 0xff; *p++ = n >> 8; *p++ = ~n & 0xff; *p++ = (~n >> 8) & 0xff;
        memcpy(p, raw + off, n);
        p += n;
        for (size_t i = 0; i < n; ++i) { a = (a + raw[off + i]) % 65521; b = (b + a) % 65521; }
    }
    uint32_t adler = (b << 16) | a;
    *p++ = adler >> 24; *p++ = adler >> 16; *p++ = adler >> 8; *p++ = adler;
    FILE *f = fopen(path, "wb");
    if (!f) { perror(path); free(raw); free(z); return; }
    fwrite("\x89PNG\r\n\x1a\n", 1, 8, f);
    uint8_t ihdr[13] = {w >> 24, w >> 16, w >> 8, w, h >> 24, h >> 16, h >> 8, h, 8, 2, 0, 0, 0};
    chunk(f, "IHDR", ihdr, 13);
    chunk(f, "IDAT", z, (size_t)(p - z));
    chunk(f, "IEND", NULL, 0);
    fclose(f);
    free(raw);
    free(z);
}

// ---------- callbacks ----------
static void core_log(enum retro_log_level level, const char *fmt, ...) {
    if (level == RETRO_LOG_DEBUG && !debug_log) return;
    static const char *names[] = {"DEBUG", "INFO", "WARN", "ERROR"};
    fprintf(stdout, "[core %s] ", names[level < 4 ? level : 3]);
    va_list ap;
    va_start(ap, fmt);
    vfprintf(stdout, fmt, ap);
    va_end(ap);
    fflush(stdout);
}

static uintptr_t get_fb(void) { return fbo; }
static retro_proc_address_t get_proc(const char *sym) { return (retro_proc_address_t)eglGetProcAddress(sym); }

static bool environment(unsigned cmd, void *data) {
    switch (cmd & ~RETRO_ENVIRONMENT_EXPERIMENTAL) {
        case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
            ((struct retro_log_callback *)data)->log = core_log;
            return true;
        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
            *(const char **)data = system_dir;
            return true;
        case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
            *(const char **)data = save_dir;
            return true;
        case RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIRECTORY:
            *(const char **)data = system_dir;
            return true;
        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
            return *(enum retro_pixel_format *)data == RETRO_PIXEL_FORMAT_XRGB8888;
        case RETRO_ENVIRONMENT_SET_HW_RENDER: {
            struct retro_hw_render_callback *cb = data;
            if (cb->context_type != RETRO_HW_CONTEXT_OPENGL_CORE && cb->context_type != RETRO_HW_CONTEXT_OPENGL) return false;
            if (cb->context_type == RETRO_HW_CONTEXT_OPENGL_CORE && (cb->version_major > 4 || (cb->version_major == 4 && cb->version_minor > 5))) return false;
            cb->get_current_framebuffer = get_fb;
            cb->get_proc_address = get_proc;
            hw = *cb;
            printf("[rh] core asks for GL %s %u.%u\n", cb->context_type == RETRO_HW_CONTEXT_OPENGL_CORE ? "core" : "compat", cb->version_major, cb->version_minor);
            return true;
        }
        case RETRO_ENVIRONMENT_GET_PREFERRED_HW_RENDER:
            *(unsigned *)data = RETRO_HW_CONTEXT_OPENGL_CORE;
            return true;
        case RETRO_ENVIRONMENT_GET_CAN_DUPE:
            *(bool *)data = true;
            return true;
        case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
            return true;
        case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
            *(unsigned *)data = 2;
            return true;
        case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2: {
            const struct retro_core_options_v2 *o = data;
            if (o) for (const struct retro_core_option_v2_definition *d = o->definitions; d->key; ++d)
                if (!opt_get(d->key)) opt_set(d->key, d->default_value ? d->default_value : (d->values[0].value ? d->values[0].value : ""));
            apply_opt_overrides();
            return true;
        }
        case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2_INTL: {
            const struct retro_core_options_v2_intl *o = data;
            return environment(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2, (void *)o->us);
        }
        case RETRO_ENVIRONMENT_GET_VARIABLE: {
            struct retro_variable *v = data;
            v->value = opt_get(v->key);
            return v->value != NULL;
        }
        case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
            *(bool *)data = false;
            return true;
        case RETRO_ENVIRONMENT_SET_MESSAGE:
            printf("[rh] OSD: %s\n", ((const struct retro_message *)data)->msg);
            return true;
        case RETRO_ENVIRONMENT_SET_MESSAGE_EXT:
            printf("[rh] OSD: %s\n", ((const struct retro_message_ext *)data)->msg);
            return true;
        case RETRO_ENVIRONMENT_GET_MESSAGE_INTERFACE_VERSION:
            *(unsigned *)data = 1;
            return true;
        case RETRO_ENVIRONMENT_SET_GEOMETRY:
        case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO:
        case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
        case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
        case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
        case RETRO_ENVIRONMENT_SET_SUBSYSTEM_INFO:
        case RETRO_ENVIRONMENT_SET_CONTENT_INFO_OVERRIDE:
        case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY:
        case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_UPDATE_DISPLAY_CALLBACK:
        case RETRO_ENVIRONMENT_SET_SERIALIZATION_QUIRKS:
        case RETRO_ENVIRONMENT_SET_PERFORMANCE_LEVEL:
            return true;
        default:
            if (debug_log) printf("[rh] unhandled environment %u\n", cmd);
            return false;
    }
}

static void video_refresh(const void *data, unsigned w, unsigned h, size_t pitch) {
    (void)pitch;
    if (data == NULL) return; // dupe
    last_w = w;
    last_h = h;
    if (!want_shot) return;
    want_shot = 0;
    uint8_t *px = malloc((size_t)w * h * 4);
    p_glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    p_glPixelStorei(GL_PACK_ALIGNMENT, 1);
    p_glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, px);
    if (hw.bottom_left_origin) { // flip to top-down
        uint8_t *tmp = malloc((size_t)w * 4);
        for (unsigned y = 0; y < h / 2; ++y) {
            memcpy(tmp, px + (size_t)y * w * 4, w * 4);
            memcpy(px + (size_t)y * w * 4, px + (size_t)(h - 1 - y) * w * 4, w * 4);
            memcpy(px + (size_t)(h - 1 - y) * w * 4, tmp, w * 4);
        }
        free(tmp);
    }
    char path[4200];
    snprintf(path, sizeof path, "%s/frame-%05u.png", out_dir, frame_no);
    write_png(path, px, w, h);
    printf("[rh] saved %s (%ux%u)\n", path, w, h);
    free(px);
}

static double audio_peak;
static size_t audio_frames;
static void audio_sample(int16_t l, int16_t r) { (void)l; (void)r; }
static size_t audio_batch(const int16_t *d, size_t frames) {
    for (size_t i = 0; i < frames * 2; ++i) { double v = abs(d[i]) / 32768.0; if (v > audio_peak) audio_peak = v; }
    audio_frames += frames;
    return frames;
}
static void input_poll(void) {}
static int16_t input_state(unsigned port, unsigned device, unsigned index, unsigned id) {
    (void)index;
    if (port != 0) return 0;
    if (device == RETRO_DEVICE_JOYPAD) {
        if (id == RETRO_DEVICE_ID_JOYPAD_MASK) {
            int16_t m = 0;
            for (int i = 0; i < 16; ++i) if (is_pressed(pad_presses, n_pad, i)) m |= 1 << i;
            return m;
        }
        return is_pressed(pad_presses, n_pad, id);
    }
    if (device == RETRO_DEVICE_KEYBOARD) return is_pressed(key_presses, n_key, id);
    return 0;
}

// ---------- main ----------
#define LOAD(sym) do { *(void **)&p_##sym = (void *)eglGetProcAddress(#sym); if (!p_##sym) { fprintf(stderr, "no %s\n", #sym); return 1; } } while (0)
#define CORE(sym) do { *(void **)&sym##_p = dlsym(lib, #sym); if (!sym##_p) { fprintf(stderr, "core lacks %s\n", #sym); return 1; } } while (0)

int main(int argc, char **argv) {
    if (argc < 5) { fprintf(stderr, "usage: %s <core.so> <game path> <out dir> <frames>\n", argv[0]); return 2; }
    setvbuf(stdout, NULL, _IOLBF, 0);
    crc_init();
    out_dir = argv[3];
    unsigned frames = (unsigned)atoi(argv[4]);
    debug_log = getenv("RH_DEBUG") != NULL;
    snprintf(system_dir, sizeof system_dir, "%s", getenv("RH_SYSTEM") ? getenv("RH_SYSTEM") : "");
    snprintf(save_dir, sizeof save_dir, "%s", getenv("RH_SAVES") ? getenv("RH_SAVES") : "");
    if (!*system_dir) snprintf(system_dir, sizeof system_dir, "%s/system", out_dir);
    if (!*save_dir) snprintf(save_dir, sizeof save_dir, "%s/saves", out_dir);
    mkdir(out_dir, 0755); mkdir(system_dir, 0755); mkdir(save_dir, 0755);
    parse_presses("RH_INPUT", pad_presses, &n_pad, 0);
    parse_presses("RH_KEYS", key_presses, &n_key, 1);
    unsigned shots[256]; int n_shots = 0;
    if (getenv("RH_SHOTS")) {
        char *copy = strdup(getenv("RH_SHOTS")), *save = NULL;
        for (char *t = strtok_r(copy, ",", &save); t && n_shots < 256; t = strtok_r(NULL, ",", &save)) shots[n_shots++] = (unsigned)atoi(t);
        free(copy);
    }

    void *lib = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!lib) { fprintf(stderr, "dlopen: %s\n", dlerror()); return 1; }
    void (*retro_set_environment_p)(retro_environment_t); void (*retro_set_video_refresh_p)(retro_video_refresh_t);
    void (*retro_set_audio_sample_p)(retro_audio_sample_t); void (*retro_set_audio_sample_batch_p)(retro_audio_sample_batch_t);
    void (*retro_set_input_poll_p)(retro_input_poll_t); void (*retro_set_input_state_p)(retro_input_state_t);
    void (*retro_init_p)(void); bool (*retro_load_game_p)(const struct retro_game_info *);
    void (*retro_get_system_av_info_p)(struct retro_system_av_info *); void (*retro_run_p)(void);
    void (*retro_unload_game_p)(void); void (*retro_deinit_p)(void);
    void (*retro_set_controller_port_device_p)(unsigned, unsigned);
    CORE(retro_set_environment); CORE(retro_set_video_refresh); CORE(retro_set_audio_sample); CORE(retro_set_audio_sample_batch);
    CORE(retro_set_input_poll); CORE(retro_set_input_state); CORE(retro_init); CORE(retro_load_game);
    CORE(retro_get_system_av_info); CORE(retro_run); CORE(retro_unload_game); CORE(retro_deinit);
    CORE(retro_set_controller_port_device);

    retro_set_environment_p(environment);
    retro_set_video_refresh_p(video_refresh);
    retro_set_audio_sample_p(audio_sample);
    retro_set_audio_sample_batch_p(audio_batch);
    retro_set_input_poll_p(input_poll);
    retro_set_input_state_p(input_state);
    retro_init_p();

    // EGL surfaceless context. The core's SET_HW_RENDER happens in retro_load_game, but making the context
    // current first is harmless and lets us create the FBO right after.
    PFNEGLGETPLATFORMDISPLAYEXTPROC getPlatformDisplay = (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");
    EGLDisplay dpy = getPlatformDisplay ? getPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL) : eglGetDisplay(EGL_DEFAULT_DISPLAY);
    EGLint major, minor;
    if (!eglInitialize(dpy, &major, &minor)) { fprintf(stderr, "eglInitialize failed 0x%x\n", eglGetError()); return 1; }
    eglBindAPI(EGL_OPENGL_API);
    EGLint cfg_attr[] = {EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_NONE};
    EGLConfig cfg; EGLint n_cfg = 0;
    if (!eglChooseConfig(dpy, cfg_attr, &cfg, 1, &n_cfg) || n_cfg < 1) { fprintf(stderr, "no EGL config\n"); return 1; }
    EGLint ctx_attr[] = {EGL_CONTEXT_MAJOR_VERSION, 4, EGL_CONTEXT_MINOR_VERSION, 5, EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT, EGL_NONE};
    EGLContext ctx = eglCreateContext(dpy, cfg, EGL_NO_CONTEXT, ctx_attr);
    if (ctx == EGL_NO_CONTEXT) { fprintf(stderr, "eglCreateContext failed 0x%x\n", eglGetError()); return 1; }
    if (!eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, ctx)) { fprintf(stderr, "eglMakeCurrent failed 0x%x\n", eglGetError()); return 1; }
    LOAD(glGenFramebuffers); LOAD(glBindFramebuffer); LOAD(glFramebufferTexture2D); LOAD(glGenRenderbuffers);
    LOAD(glBindRenderbuffer); LOAD(glRenderbufferStorage); LOAD(glFramebufferRenderbuffer); LOAD(glCheckFramebufferStatus);
    LOAD(glGenTextures); LOAD(glBindTexture); LOAD(glTexImage2D); LOAD(glReadPixels); LOAD(glPixelStorei); LOAD(glGetString); LOAD(glFinish);
    printf("[rh] GL: %s / %s\n", p_glGetString(GL_RENDERER), p_glGetString(GL_VERSION));

    struct retro_game_info game = {argv[2], NULL, 0, NULL};
    if (!retro_load_game_p(&game)) { printf("[rh] retro_load_game FAILED\n"); return 3; }
    retro_set_controller_port_device_p(0, RETRO_DEVICE_JOYPAD);
    struct retro_system_av_info av;
    retro_get_system_av_info_p(&av);
    printf("[rh] av: base %ux%u max %ux%u fps %.2f rate %.0f\n", av.geometry.base_width, av.geometry.base_height, av.geometry.max_width, av.geometry.max_height, av.timing.fps, av.timing.sample_rate);

    unsigned fw = av.geometry.max_width > 1920 ? av.geometry.max_width : 1920, fh = av.geometry.max_height > 1080 ? av.geometry.max_height : 1080;
    GLuint tex, rb;
    p_glGenTextures(1, &tex);
    p_glBindTexture(GL_TEXTURE_2D, tex);
    p_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, fw, fh, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    p_glGenRenderbuffers(1, &rb);
    p_glBindRenderbuffer(GL_RENDERBUFFER, rb);
    p_glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8, fw, fh);
    p_glGenFramebuffers(1, &fbo);
    p_glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    p_glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
    p_glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, rb);
    if (p_glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) { fprintf(stderr, "FBO incomplete\n"); return 1; }
    if (hw.context_reset) hw.context_reset();

    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    for (frame_no = 1; frame_no <= frames; ++frame_no) {
        want_shot = frame_no == frames;
        for (int i = 0; i < n_shots; ++i) if (shots[i] == frame_no) want_shot = 1;
        retro_run_p();
        if (want_shot) printf("[rh] frame %u: no new frame to save (core duped)\n", frame_no);
        want_shot = 0;
        if (frame_no % 300 == 0) {
            printf("[rh] frame %u: audio peak %.3f over last 300 frames (%zu samples)\n", frame_no, audio_peak, audio_frames);
            audio_peak = 0; audio_frames = 0;
        }
    }
    clock_gettime(CLOCK_MONOTONIC, &t1);
    printf("[rh] ran %u frames in %.1fs, last video %ux%u\n", frames, (t1.tv_sec - t0.tv_sec) + (t1.tv_nsec - t0.tv_nsec) / 1e9, last_w, last_h);
    retro_unload_game_p();
    retro_deinit_p();
    return 0;
}
