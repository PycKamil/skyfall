#include "core.h"
#include "cJSON.h"
#include <ctype.h>
#include <string.h>
#include <stdio.h>
#define CTRL 0x11
#define ALT 0x12
const Shortcut shortcuts[] = {{"copy", CTRL, 'C'},
                              {"paste", CTRL, 'V'},
                              {"cut", CTRL, 'X'},
                              {"select all", CTRL, 'A'},
                              {"undo", CTRL, 'Z'},
                              {"redo", CTRL, 'Y'},
                              {"save", CTRL, 'S'},
                              {"find", CTRL, 'F'},
                              {"new tab", CTRL, 'T'},
                              {"close tab", CTRL, 'W'},
                              {"address bar", CTRL, 'L'},
                              {"print", CTRL, 'P'},
                              {"back", ALT, 0x25},
                              {"forward", ALT, 0x27},
                              {"refresh", 0, 0x74},
                              {"enter", 0, 13},
                              {"tab", 0, 9},
                              {"escape", 0, 27},
                              {"space", 0, 32},
                              {"backspace", 0, 8},
                              {"up", 0, 38},
                              {"down", 0, 40},
                              {"left", 0, 37},
                              {"right", 0, 39},
                              {"home", 0, 36},
                              {"end", 0, 35},
                              {"page up", 0, 33},
                              {"page down", 0, 34},
                              {NULL, 0, 0}};
const char *const apps[] = {"notepad", "calculator", "explorer", "paint", NULL};
static bool prefix(const char *s, const char *p) {
    while (*p)
        if (tolower((unsigned char)*s++) != *p++)
            return false;
    return true;
}
static bool eq(const char *s, const char *p) { return prefix(s, p) && s[strlen(p)] == 0; }
int shortcut(const char *s) {
    for (int i = 0; shortcuts[i].name; i++)
        if (eq(s, shortcuts[i].name))
            return i;
    return -1;
}
int app_index(const char *s) {
    for (int i = 0; apps[i]; i++)
        if (eq(s, apps[i]))
            return i;
    return -1;
}
bool local_name(const char *s) {
    if (!s || !*s || strlen(s) > 110 || !isalnum((unsigned char)*s))
        return false;
    for (; *s; s++)
        if ((!isalnum((unsigned char)*s) && !strchr("_-.:/", *s)) || prefix(s, "cloud") ||
            prefix(s, ".."))
            return false;
    return true;
}
static bool safe_string(const char *s) {
    if (!s || !*s || strlen(s) >= sizeof(((Action *)0)->value))
        return false;
    for (; *s; s++)
        if ((unsigned char)*s < 32 || *s == 127)
            return false;
    return true;
}
bool instant(const char *s, Action *a) {
    *a = (Action){0};
    if (!safe_string(s))
        return false;
    if (prefix(s, "open ") && (a->id = app_index(s + 5)) >= 0)
        a->kind = OPEN_APP;
    else if (prefix(s, "type ") && s[5]) {
        a->kind = TYPE_TEXT;
        strcpy(a->value, s + 5);
    } else if (eq(s, "scroll up") || eq(s, "scroll down")) {
        a->kind = SCROLL;
        a->id = eq(s, "scroll up") ? 1 : -1;
    } else if ((a->id = shortcut(prefix(s, "press ") ? s + 6 : s)) >= 0)
        a->kind = KEY;
    return a->kind != INVALID;
}
static bool coord(cJSON *n, int limit) {
    return cJSON_IsNumber(n) && n->valuedouble >= 1 && n->valuedouble <= limit &&
           n->valuedouble == n->valueint;
}
bool parse_action(const char *json, int count, bool visual, Action *out) {
    *out = (Action){0};
    if (!json || strstr(json, "\\u0000"))
        return false;
    cJSON *o = cJSON_ParseWithOpts(json, NULL, 1);
    Action a = {0};
    if (!cJSON_IsObject(o))
        goto done;
    const char *k = cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(o, "action"));
    cJSON *v = cJSON_GetObjectItemCaseSensitive(o, "value");
    const char *s = cJSON_GetStringValue(v);
    if (!k || !v || cJSON_GetArraySize(o) != 2)
        goto done;
    if (!strcmp(k, "click") && coord(v, count)) {
        a.kind = CLICK;
        a.id = v->valueint;
    } else if (!strcmp(k, "point") && visual && cJSON_IsArray(v) && cJSON_GetArraySize(v) == 2 &&
               coord(v->child, 999) && coord(v->child->next, 999)) {
        a.kind = VISUAL_CLICK;
        a.x = v->child->valueint;
        a.y = v->child->next->valueint;
    } else if (s && *s && strlen(s) < sizeof(a.value)) {
        if (!strcmp(k, "reply"))
            a.kind = REPLY;
        else if (!strcmp(k, "type") && safe_string(s))
            a.kind = TYPE_TEXT;
        else if (!strcmp(k, "key") && (a.id = shortcut(s)) >= 0)
            a.kind = KEY;
        else if (!strcmp(k, "scroll") && (eq(s, "up") || eq(s, "down"))) {
            a.kind = SCROLL;
            a.id = eq(s, "up") ? 1 : -1;
        }
        strcpy(a.value, s);
    }
done:
    cJSON_Delete(o);
    *out = a;
    return a.kind != INVALID;
}
