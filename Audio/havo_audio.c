/*
  HavoHTX: тонкая прослойка над miniaudio.
  Только устройство вывода: miniaudio просит кадры, их заполняет
  функция обратного вызова из Pascal (синтез и смешивание там).
  Декодеры, кодеры, граф узлов и движок miniaudio отключены — меньше DLL.
*/
#define MA_NO_DECODING
#define MA_NO_ENCODING
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_ENGINE
#define MA_NO_GENERATION
#define MA_NO_WAV
#define MA_NO_FLAC
#define MA_NO_MP3
#define MINIAUDIO_IMPLEMENTATION
#include "../ThirdParty/miniaudio/miniaudio.h"

#ifdef _WIN32
  #define HAVO_API __declspec(dllexport)
#else
  #define HAVO_API __attribute__((visibility("default")))
#endif

typedef void (*havo_fill_proc)(void* user, float* out, ma_uint32 frames);

static ma_device g_device;
static int g_open = 0;
static havo_fill_proc g_fill = NULL;
static void* g_user = NULL;

static void data_callback(ma_device* device, void* output, const void* input, ma_uint32 frames)
{
    (void)device; (void)input;
    if (g_fill != NULL)
        g_fill(g_user, (float*)output, frames);
}

/* 0 — успех, иначе код ошибки miniaudio. Формат всегда float32. */
HAVO_API int havo_audio_open(ma_uint32 sample_rate, ma_uint32 channels, ma_uint32 period_ms,
    havo_fill_proc fill, void* user)
{
    ma_device_config config;
    ma_result result;
    if (g_open)
        return MA_INVALID_OPERATION;
    config = ma_device_config_init(ma_device_type_playback);
    config.playback.format = ma_format_f32;
    config.playback.channels = channels;
    config.sampleRate = sample_rate;
    /* Длинные периоды: реже просыпаемся, звук погоды задержки не боится */
    config.periodSizeInMilliseconds = period_ms;
    config.performanceProfile = ma_performance_profile_conservative;
    config.dataCallback = data_callback;
    g_fill = fill;
    g_user = user;
    result = ma_device_init(NULL, &config, &g_device);
    if (result != MA_SUCCESS)
        return result;
    g_open = 1;
    return MA_SUCCESS;
}

HAVO_API int havo_audio_start(void)
{
    return g_open ? ma_device_start(&g_device) : MA_INVALID_OPERATION;
}

HAVO_API int havo_audio_stop(void)
{
    return g_open ? ma_device_stop(&g_device) : MA_INVALID_OPERATION;
}

HAVO_API void havo_audio_close(void)
{
    if (!g_open)
        return;
    ma_device_uninit(&g_device);
    g_open = 0;
}

/* Частота, которую дало устройство (может отличаться от запрошенной) */
HAVO_API ma_uint32 havo_audio_sample_rate(void)
{
    return g_open ? g_device.sampleRate : 0;
}
