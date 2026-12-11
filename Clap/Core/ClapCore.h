// ClapCore – a small libretro frontend that drives the Azahar 3DS core.
// Swift talks to the emulator only through these functions.

#ifndef CLAP_CORE_H
#define CLAP_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Loads the core library and calls retro_init. Returns 0 on success.
int clap_core_load(const char *core_path, const char *system_dir, const char *save_dir,
                   const char *log_path, int jit_capable);

/// Sets a core option (e.g. "citra_graphics_api" = "Software"). Call before clap_game_load.
void clap_set_option(const char *key, const char *value);

/// Loads a game file. Returns 0 on success.
int clap_game_load(const char *rom_path);

/// Starts the emulation thread.
void clap_start(void);
/// Stops the emulation thread and unloads the game.
void clap_stop(void);
int clap_is_running(void);

void clap_set_paused(int paused);
/// speed <= 1 means normal speed.
void clap_set_speed(float speed);
float clap_measured_fps(void);
double clap_sample_rate(void);

/// Last error message (empty string if none).
const char *clap_last_error(void);

// ---- Input -------------------------------------------------------------
/// id = RETRO_DEVICE_ID_JOYPAD_* value.
void clap_set_button(int id, int pressed);
/// Circle pad, -1…1 on both axes (y positive = down).
void clap_set_analog(float x, float y);
/// Touch on the whole video frame, u/v in 0…1.
void clap_set_pointer(float u, float v, int pressed);

// ---- Video -------------------------------------------------------------
/// Current frame size and number; returns 0 if no frame exists yet.
int clap_frame_info(int *width, int *height, uint64_t *frame_number);
/// Copies the latest XRGB8888 frame (tightly packed) into dst. Returns bytes copied.
int clap_copy_frame(void *dst, int capacity_bytes);

// ---- Audio -------------------------------------------------------------
/// Reads interleaved stereo int16 frames. Missing frames are filled with silence.
int clap_audio_read(int16_t *out, int frames);

// ---- Save states -------------------------------------------------------
/// Both block until the emulation thread has handled the request. Return 0 on success.
int clap_save_state(const char *path);
int clap_load_state(const char *path);

#ifdef __cplusplus
}
#endif

#endif
