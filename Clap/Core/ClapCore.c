// ClapCore – a small libretro frontend that drives the Azahar 3DS core.
// The core is loaded at runtime with dlopen and runs on its own thread.

#include "ClapCore.h"
#include "libretro.h"

#include <dlfcn.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

// ---------------------------------------------------------------------------
// Core symbols

typedef struct {
    void (*set_environment)(retro_environment_t);
    void (*set_video_refresh)(retro_video_refresh_t);
    void (*set_audio_sample)(retro_audio_sample_t);
    void (*set_audio_sample_batch)(retro_audio_sample_batch_t);
    void (*set_input_poll)(retro_input_poll_t);
    void (*set_input_state)(retro_input_state_t);
    void (*init)(void);
    void (*deinit)(void);
    void (*get_system_info)(struct retro_system_info *);
    void (*get_system_av_info)(struct retro_system_av_info *);
    bool (*load_game)(const struct retro_game_info *);
    void (*unload_game)(void);
    void (*run)(void);
    size_t (*serialize_size)(void);
    bool (*serialize)(void *, size_t);
    bool (*unserialize)(const void *, size_t);
} CoreFns;

static CoreFns core;
static void *core_handle;
static bool core_inited;

static char system_dir[1024];
static char save_dir[1024];
static char last_error[512];
static FILE *log_file;
static bool jit_capable;

static void set_error(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(last_error, sizeof last_error, fmt, ap);
    va_end(ap);
    if (log_file) {
        fprintf(log_file, "[Clap] ERROR: %s\n", last_error);
        fflush(log_file);
    }
}

const char *clap_last_error(void) { return last_error; }

static void clap_log(const char *fmt, ...) {
    if (!log_file) return;
    va_list ap;
    va_start(ap, fmt);
    fprintf(log_file, "[Clap] ");
    vfprintf(log_file, fmt, ap);
    fprintf(log_file, "\n");
    fflush(log_file);
    va_end(ap);
}

static void core_log(enum retro_log_level level, const char *fmt, ...) {
    if (!log_file) return;
    static const char *names[] = {"DEBUG", "INFO", "WARN", "ERROR"};
    va_list ap;
    va_start(ap, fmt);
    fprintf(log_file, "[Azahar %s] ", level <= RETRO_LOG_ERROR ? names[level] : "?");
    vfprintf(log_file, fmt, ap);
    va_end(ap);
    fflush(log_file);
}

// ---------------------------------------------------------------------------
// Options

#define MAX_OPTS 48
typedef struct { char key[96]; char value[96]; } Option;
static Option options[MAX_OPTS];
static int option_count;
static bool options_dirty;
static pthread_mutex_t option_lock = PTHREAD_MUTEX_INITIALIZER;

void clap_set_option(const char *key, const char *value) {
    pthread_mutex_lock(&option_lock);
    for (int i = 0; i < option_count; i++) {
        if (strcmp(options[i].key, key) == 0) {
            snprintf(options[i].value, sizeof options[i].value, "%s", value);
            options_dirty = true;
            pthread_mutex_unlock(&option_lock);
            return;
        }
    }
    if (option_count < MAX_OPTS) {
        snprintf(options[option_count].key, sizeof options[option_count].key, "%s", key);
        snprintf(options[option_count].value, sizeof options[option_count].value, "%s", value);
        option_count++;
        options_dirty = true;
    }
    pthread_mutex_unlock(&option_lock);
}

// ---------------------------------------------------------------------------
// Input

static volatile uint32_t buttons;
static volatile int16_t analog_x, analog_y;
static volatile int16_t pointer_x, pointer_y;
static volatile int pointer_down;

static int16_t clamp16(float v) {
    if (v > 1) v = 1;
    if (v < -1) v = -1;
    return (int16_t)(v * 32767.0f);
}

void clap_set_button(int id, int pressed) {
    if (id < 0 || id > 31) return;
    if (pressed) __atomic_or_fetch(&buttons, 1u << id, __ATOMIC_RELAXED);
    else __atomic_and_fetch(&buttons, ~(1u << id), __ATOMIC_RELAXED);
}

void clap_set_analog(float x, float y) {
    analog_x = clamp16(x);
    analog_y = clamp16(y);
}

void clap_set_pointer(float u, float v, int pressed) {
    pointer_x = clamp16(u * 2.0f - 1.0f);
    pointer_y = clamp16(v * 2.0f - 1.0f);
    pointer_down = pressed;
}

static void input_poll(void) {}

static int16_t input_state(unsigned port, unsigned device, unsigned index, unsigned id) {
    if (port != 0) return 0;
    switch (device) {
    case RETRO_DEVICE_JOYPAD:
        return id < 32 ? (int16_t)((buttons >> id) & 1u) : 0;
    case RETRO_DEVICE_ANALOG:
        if (index == RETRO_DEVICE_INDEX_ANALOG_LEFT) {
            if (id == RETRO_DEVICE_ID_ANALOG_X) return analog_x;
            if (id == RETRO_DEVICE_ID_ANALOG_Y) return analog_y;
        }
        return 0;
    case RETRO_DEVICE_POINTER:
        if (index != 0) return 0;
        if (id == RETRO_DEVICE_ID_POINTER_X) return pointer_x;
        if (id == RETRO_DEVICE_ID_POINTER_Y) return pointer_y;
        if (id == RETRO_DEVICE_ID_POINTER_PRESSED) return (int16_t)pointer_down;
        if (id == RETRO_DEVICE_ID_POINTER_COUNT) return pointer_down ? 1 : 0;
        return 0;
    default:
        return 0;
    }
}

// ---------------------------------------------------------------------------
// Video

static pthread_mutex_t video_lock = PTHREAD_MUTEX_INITIALIZER;
static uint8_t *frame_buf;
static size_t frame_cap;
static int frame_w, frame_h;
static uint64_t frame_no;

static void video_refresh(const void *data, unsigned width, unsigned height, size_t pitch) {
    if (!data || data == RETRO_HW_FRAME_BUFFER_VALID || width == 0 || height == 0) return;
    size_t row = (size_t)width * 4;
    size_t need = row * height;
    pthread_mutex_lock(&video_lock);
    if (need > frame_cap) {
        uint8_t *nb = realloc(frame_buf, need);
        if (!nb) { pthread_mutex_unlock(&video_lock); return; }
        frame_buf = nb;
        frame_cap = need;
    }
    const uint8_t *src = data;
    for (unsigned y = 0; y < height; y++) memcpy(frame_buf + y * row, src + y * pitch, row);
    frame_w = (int)width;
    frame_h = (int)height;
    frame_no++;
    pthread_mutex_unlock(&video_lock);
}

int clap_frame_info(int *width, int *height, uint64_t *frame_number) {
    pthread_mutex_lock(&video_lock);
    *width = frame_w;
    *height = frame_h;
    *frame_number = frame_no;
    int ok = frame_no > 0;
    pthread_mutex_unlock(&video_lock);
    return ok;
}

int clap_copy_frame(void *dst, int capacity_bytes) {
    pthread_mutex_lock(&video_lock);
    int bytes = frame_w * frame_h * 4;
    if (bytes > capacity_bytes || !frame_buf) bytes = 0;
    else memcpy(dst, frame_buf, (size_t)bytes);
    pthread_mutex_unlock(&video_lock);
    return bytes;
}

// ---------------------------------------------------------------------------
// Audio (ring buffer of interleaved stereo int16 frames)

#define AUDIO_FRAMES (1 << 15)
static int16_t audio_ring[AUDIO_FRAMES * 2];
static uint64_t audio_w, audio_r;
static pthread_mutex_t audio_lock = PTHREAD_MUTEX_INITIALIZER;

static size_t audio_batch(const int16_t *data, size_t frames) {
    pthread_mutex_lock(&audio_lock);
    for (size_t i = 0; i < frames; i++) {
        if (audio_w - audio_r >= AUDIO_FRAMES) break; // full: drop (e.g. fast forward)
        size_t at = (size_t)(audio_w % AUDIO_FRAMES) * 2;
        audio_ring[at] = data[i * 2];
        audio_ring[at + 1] = data[i * 2 + 1];
        audio_w++;
    }
    pthread_mutex_unlock(&audio_lock);
    return frames;
}

static void audio_sample(int16_t l, int16_t r) {
    int16_t d[2] = {l, r};
    audio_batch(d, 1);
}

int clap_audio_read(int16_t *out, int frames) {
    pthread_mutex_lock(&audio_lock);
    int got = 0;
    while (got < frames && audio_r < audio_w) {
        size_t at = (size_t)(audio_r % AUDIO_FRAMES) * 2;
        out[got * 2] = audio_ring[at];
        out[got * 2 + 1] = audio_ring[at + 1];
        audio_r++;
        got++;
    }
    pthread_mutex_unlock(&audio_lock);
    if (got < frames) memset(out + got * 2, 0, (size_t)(frames - got) * 4);
    return got;
}

static void audio_reset(void) {
    pthread_mutex_lock(&audio_lock);
    audio_w = audio_r = 0;
    pthread_mutex_unlock(&audio_lock);
}

// ---------------------------------------------------------------------------
// Environment

static volatile float speed = 1.0f;

static bool environment(unsigned cmd, void *data) {
    switch (cmd) {
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
    case RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIRECTORY:
        *(const char **)data = system_dir;
        return true;
    case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
        *(const char **)data = save_dir;
        return true;
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
        return *(const enum retro_pixel_format *)data == RETRO_PIXEL_FORMAT_XRGB8888;
    case RETRO_ENVIRONMENT_GET_VARIABLE: {
        struct retro_variable *var = data;
        var->value = NULL;
        pthread_mutex_lock(&option_lock);
        for (int i = 0; i < option_count; i++) {
            if (var->key && strcmp(options[i].key, var->key) == 0) {
                var->value = options[i].value;
                break;
            }
        }
        pthread_mutex_unlock(&option_lock);
        return var->value != NULL;
    }
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
        *(bool *)data = options_dirty;
        options_dirty = false;
        return true;
    case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
        *(unsigned *)data = 2;
        return true;
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS:
    case RETRO_ENVIRONMENT_SET_VARIABLES:
    case RETRO_ENVIRONMENT_SET_SERIALIZATION_QUIRKS:
    case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
    case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
    case RETRO_ENVIRONMENT_SET_MEMORY_MAPS:
    case RETRO_ENVIRONMENT_SET_GEOMETRY:
    case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
    case RETRO_ENVIRONMENT_SET_PERFORMANCE_LEVEL:
        return true;
    case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
        ((struct retro_log_callback *)data)->log = core_log;
        return true;
    case RETRO_ENVIRONMENT_SET_MESSAGE: {
        const struct retro_message *m = data;
        clap_log("Meldung: %s", m->msg ? m->msg : "");
        return true;
    }
    case RETRO_ENVIRONMENT_SET_MESSAGE_EXT: {
        const struct retro_message_ext *m = data;
        clap_log("Meldung: %s", m->msg ? m->msg : "");
        return true;
    }
    case RETRO_ENVIRONMENT_GET_JIT_CAPABLE:
        *(bool *)data = jit_capable;
        return true;
    case RETRO_ENVIRONMENT_GET_CAN_DUPE:
        *(bool *)data = true;
        return true;
    case RETRO_ENVIRONMENT_GET_FASTFORWARDING:
        *(bool *)data = speed > 1.01f;
        return true;
    case RETRO_ENVIRONMENT_GET_LANGUAGE:
        *(unsigned *)data = RETRO_LANGUAGE_GERMAN;
        return true;
    case RETRO_ENVIRONMENT_GET_USERNAME:
        *(const char **)data = "Clap";
        return true;
    case RETRO_ENVIRONMENT_SHUTDOWN:
        clap_log("Kern hat Beenden angefordert");
        return true;
    default:
        // SET_HW_RENDER, sensors, microphone, VFS … are not supported yet.
        return false;
    }
}

// ---------------------------------------------------------------------------
// Loading

#define LOAD_SYM(field, name)                                   \
    do {                                                        \
        *(void **)&core.field = dlsym(core_handle, name);        \
        if (!core.field) {                                      \
            set_error("Symbol %s fehlt im Kern", name);          \
            return 2;                                           \
        }                                                       \
    } while (0)

int clap_core_load(const char *core_path, const char *sys, const char *save,
                   const char *log_path, int jit) {
    last_error[0] = 0;
    snprintf(system_dir, sizeof system_dir, "%s", sys);
    snprintf(save_dir, sizeof save_dir, "%s", save);
    jit_capable = jit != 0;
    if (!log_file && log_path) log_file = fopen(log_path, "a");
    clap_log("---- Start, JIT %s ----", jit ? "verfügbar" : "nicht verfügbar");

    if (core_inited) return 0;
    if (!core_handle) {
        core_handle = dlopen(core_path, RTLD_LAZY | RTLD_LOCAL);
        if (!core_handle) {
            set_error("Kern konnte nicht geladen werden: %s", dlerror());
            return 1;
        }
    }
    LOAD_SYM(set_environment, "retro_set_environment");
    LOAD_SYM(set_video_refresh, "retro_set_video_refresh");
    LOAD_SYM(set_audio_sample, "retro_set_audio_sample");
    LOAD_SYM(set_audio_sample_batch, "retro_set_audio_sample_batch");
    LOAD_SYM(set_input_poll, "retro_set_input_poll");
    LOAD_SYM(set_input_state, "retro_set_input_state");
    LOAD_SYM(init, "retro_init");
    LOAD_SYM(deinit, "retro_deinit");
    LOAD_SYM(get_system_info, "retro_get_system_info");
    LOAD_SYM(get_system_av_info, "retro_get_system_av_info");
    LOAD_SYM(load_game, "retro_load_game");
    LOAD_SYM(unload_game, "retro_unload_game");
    LOAD_SYM(run, "retro_run");
    LOAD_SYM(serialize_size, "retro_serialize_size");
    LOAD_SYM(serialize, "retro_serialize");
    LOAD_SYM(unserialize, "retro_unserialize");

    core.set_environment(environment);
    core.set_video_refresh(video_refresh);
    core.set_audio_sample(audio_sample);
    core.set_audio_sample_batch(audio_batch);
    core.set_input_poll(input_poll);
    core.set_input_state(input_state);
    core.init();
    core_inited = true;

    struct retro_system_info info = {0};
    core.get_system_info(&info);
    clap_log("Kern: %s %s", info.library_name ? info.library_name : "?",
             info.library_version ? info.library_version : "");
    return 0;
}

static double av_fps = 60.0;
static double av_rate = 32728.0;
static bool game_loaded;

double clap_sample_rate(void) { return av_rate; }

int clap_game_load(const char *rom_path) {
    last_error[0] = 0;
    if (!core_inited) { set_error("Kern nicht initialisiert"); return 1; }
    clap_log("Lade Spiel: %s", rom_path);
    struct retro_game_info game = {rom_path, NULL, 0, NULL};
    if (!core.load_game(&game)) {
        set_error("Das Spiel konnte nicht geladen werden (Details im Log)");
        return 2;
    }
    struct retro_system_av_info av = {0};
    core.get_system_av_info(&av);
    if (av.timing.fps > 1) av_fps = av.timing.fps;
    if (av.timing.sample_rate > 1000) av_rate = av.timing.sample_rate;
    clap_log("Spiel geladen: %ux%u @ %.2f fps, %.0f Hz", av.geometry.base_width,
             av.geometry.base_height, av_fps, av_rate);
    game_loaded = true;
    pthread_mutex_lock(&video_lock);
    frame_no = 0;
    pthread_mutex_unlock(&video_lock);
    audio_reset();
    return 0;
}

// ---------------------------------------------------------------------------
// Emulation thread

static pthread_t emu_thread;
static volatile int running;
static volatile int paused;
static float fps_measured;

typedef struct { int op; char path[1024]; int result; bool done; } StateRequest;
static StateRequest request;
static pthread_mutex_t request_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t request_cond = PTHREAD_COND_INITIALIZER;

static double now_seconds(void) {
    static mach_timebase_info_data_t tb;
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (double)mach_absolute_time() * tb.numer / tb.denom / 1e9;
}

static int do_save(const char *path) {
    size_t size = core.serialize_size();
    if (size == 0) { set_error("Spielstand wird nicht unterstützt"); return 1; }
    void *buf = malloc(size);
    if (!buf) return 2;
    int rc = 0;
    if (!core.serialize(buf, size)) { set_error("Speichern fehlgeschlagen"); rc = 3; }
    else {
        FILE *f = fopen(path, "wb");
        if (!f || fwrite(buf, 1, size, f) != size) { set_error("Datei nicht schreibbar"); rc = 4; }
        if (f) fclose(f);
    }
    free(buf);
    return rc;
}

static int do_load(const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f) { set_error("Spielstand nicht gefunden"); return 1; }
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    void *buf = malloc((size_t)size);
    int rc = 0;
    if (!buf || fread(buf, 1, (size_t)size, f) != (size_t)size) rc = 2;
    else if (!core.unserialize(buf, (size_t)size)) { set_error("Laden fehlgeschlagen"); rc = 3; }
    fclose(f);
    free(buf);
    return rc;
}

static void handle_request(void) {
    pthread_mutex_lock(&request_lock);
    if (request.op && !request.done) {
        request.result = request.op == 1 ? do_save(request.path) : do_load(request.path);
        request.done = true;
        pthread_cond_broadcast(&request_cond);
    }
    pthread_mutex_unlock(&request_lock);
}

static void *emu_main(void *arg) {
    (void)arg;
    double next = now_seconds();
    double fps_t0 = next;
    int fps_frames = 0;
    while (running) {
        handle_request();
        if (paused) {
            usleep(8000);
            next = now_seconds();
            continue;
        }
        core.run();
        fps_frames++;
        double t = now_seconds();
        if (t - fps_t0 >= 1.0) {
            fps_measured = (float)(fps_frames / (t - fps_t0));
            fps_frames = 0;
            fps_t0 = t;
        }
        float s = speed < 1.0f ? 1.0f : speed;
        next += 1.0 / (av_fps * s);
        double wait = next - now_seconds();
        if (wait > 0) usleep((useconds_t)(wait * 1e6));
        else if (wait < -0.1) next = now_seconds(); // too slow: don't try to catch up
    }
    return NULL;
}

void clap_start(void) {
    if (running || !game_loaded) return;
    running = 1;
    paused = 0;
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 16 * 1024 * 1024);
    pthread_create(&emu_thread, &attr, emu_main, NULL);
    pthread_attr_destroy(&attr);
}

void clap_stop(void) {
    if (running) {
        running = 0;
        pthread_join(emu_thread, NULL);
    }
    if (game_loaded) {
        core.unload_game();
        game_loaded = false;
        clap_log("Spiel beendet");
    }
}

int clap_is_running(void) { return running; }
void clap_set_paused(int p) { paused = p; }
void clap_set_speed(float s) { speed = s; }
float clap_measured_fps(void) { return fps_measured; }

static int state_request(int op, const char *path) {
    if (!running) return op == 1 ? do_save(path) : do_load(path);
    pthread_mutex_lock(&request_lock);
    request.op = op;
    request.done = false;
    snprintf(request.path, sizeof request.path, "%s", path);
    while (!request.done) pthread_cond_wait(&request_cond, &request_lock);
    int rc = request.result;
    request.op = 0;
    pthread_mutex_unlock(&request_lock);
    return rc;
}

int clap_save_state(const char *path) { return state_request(1, path); }
int clap_load_state(const char *path) { return state_request(2, path); }
