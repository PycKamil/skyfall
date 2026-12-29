#pragma once
#define WIN32_LEAN_AND_MEAN
#define COBJMACROS
#define UNICODE
#define _UNICODE
#ifndef _CRT_SECURE_NO_WARNINGS
#define _CRT_SECURE_NO_WARNINGS
#endif
#include <windows.h>
#include <objbase.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include "core.h"
#define LEN(a) (sizeof(a) / sizeof((a)[0]))
#define DROP(p)                                                                                        \
    do {                                                                                               \
        if (p) {                                                                                       \
            IUnknown_Release((IUnknown *)(p));                                                         \
            (p) = NULL;                                                                                \
        }                                                                                              \
    } while (0)
#define COPY(dst, src) lstrcpynW(dst, src, (int)LEN(dst))
#define WM_PLAN (WM_APP + 10)
#define WM_VOICE (WM_APP + 11)
#define WM_TRAY (WM_APP + 12)
#define MAX_CONTROLS 128
typedef struct {
    HWND win;
    DWORD pid;
    wchar_t title[256], exe[128];
} Target;
typedef struct {
    RECT box;
    wchar_t name[128];
    int role;
} Control;
typedef struct {
    HWND owner;
    LONG serial;
    Target target;
    BOOL vision, modelUsed;
    wchar_t request[401], model[112], message[1900];
    char previous[4096];
    int step;
    Action action;
    Control items[MAX_CONTROLS];
    int count;
    RECT window;
    POINT point;
    COLORREF sample[9];
    HWND focus;
} Job;
extern volatile LONG generation;
static inline int utf8(const wchar_t *s, char *b, int n) {
    return WideCharToMultiByte(CP_UTF8, 0, s, -1, b, n, NULL, NULL);
}
static inline int wide(const char *s, wchar_t *b, int n) {
    return MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, b, n);
}
static inline BOOL active(Job *j) { return j->serial == InterlockedCompareExchange(&generation, 0, 0); }
BOOL get_target(HWND w, Target *t);
BOOL same_target(const Target *t);
void observe(Job *j);
void plan(Job *j);
void describe(Job *j);
BOOL perform(Job *j);
void preview(Job *j);
char *capture(HWND w);
BOOL voice_start(HWND w);
void voice_stop(void);
BOOL voice_text(wchar_t *out, int n);
void speak(const wchar_t *s);
void speech_exit(void);
typedef struct {
    float x, y, w, h;
} Box;
BOOL begin_frame(HWND w, float scale);
void end_frame(void);
void close_graphics(void);
void fill(Box b, float rad, unsigned color);
void label(Box b, const wchar_t *s, float size, unsigned color, int flags);
enum { BOLD = 1, CENTER = 2, WRAP = 4, ICON = 8 };

BOOL graphics_test(HWND w);
