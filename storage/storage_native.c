#ifdef __cplusplus
extern "C" {
#endif

#include <stdint.h>
#include <stdio.h>
#include <time.h>

#ifdef _WIN32
#include <windows.h>
#else
#include <sys/time.h>
#include <unistd.h>
#endif

#include "moonbit.h"

MOONBIT_FFI_EXPORT int64_t symnote_storage_epoch_millis(void) {
#ifdef _WIN32
  FILETIME ft;
  ULARGE_INTEGER ticks;
  GetSystemTimeAsFileTime(&ft);
  ticks.LowPart = ft.dwLowDateTime;
  ticks.HighPart = ft.dwHighDateTime;
  return (int64_t)((ticks.QuadPart - 116444736000000000ULL) / 10000ULL);
#else
  struct timeval tv;
  gettimeofday(&tv, NULL);
  return (int64_t)tv.tv_sec * 1000LL + (int64_t)tv.tv_usec / 1000LL;
#endif
}

MOONBIT_FFI_EXPORT int32_t symnote_storage_atomic_replace(
    moonbit_bytes_t temporary_path,
    moonbit_bytes_t target_path) {
#ifdef _WIN32
  return MoveFileExA(
             (const char *)temporary_path,
             (const char *)target_path,
             MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)
             ? 0
             : -1;
#else
  return rename((const char *)temporary_path, (const char *)target_path);
#endif
}

#ifdef __cplusplus
}
#endif
