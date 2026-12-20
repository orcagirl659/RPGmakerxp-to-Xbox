/*
 * Stand-ins for Win32 functions that llvm-mingw's prebuilt runtime calls but UWP doesn't provide.
 * build-core.sh compiles this into libuwpshims.a and links it into the uwp core only.
 *
 * The runtime was compiled to call these through dllimport, so each one is exposed as the
 * __imp_<name> pointer the linker looks for, pointing at our implementation.
 */
#include <windows.h>

/* libc++'s std::thread::hardware_concurrency(). GetNativeSystemInfo is allowed in UWP; it counts
   the processors in the current group, which is all of them on an Xbox or a typical PC. */
static DWORD WINAPI uwp_GetActiveProcessorCount(WORD group)
{
    SYSTEM_INFO info;
    (void)group;
    GetNativeSystemInfo(&info);
    return info.dwNumberOfProcessors;
}
DWORD (WINAPI *__imp_GetActiveProcessorCount)(WORD) = uwp_GetActiveProcessorCount;
