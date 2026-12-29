#pragma once
#include <stdbool.h>
#include <stddef.h>
typedef enum { INVALID, REPLY, CLICK, TYPE_TEXT, KEY, SCROLL, OPEN_APP, VISUAL_CLICK } Kind;
typedef struct {
    Kind kind;
    int id, x, y;
    char value[1800];
} Action;
typedef struct {
    const char *name;
    int mod, key;
} Shortcut;
extern const Shortcut shortcuts[];
extern const char *const apps[];
int shortcut(const char *s);
int app_index(const char *s);
bool local_name(const char *s);
bool parse_action(const char *json, int count, bool visual, Action *out);
bool instant(const char *s, Action *out);
