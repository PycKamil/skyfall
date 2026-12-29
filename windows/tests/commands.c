#include "core.h"
#include <stdio.h>
#include <string.h>
#define CHECK(x)                                                                                       \
    do {                                                                                               \
        if (!(x)) {                                                                                    \
            fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x);                                            \
            return 1;                                                                                  \
        }                                                                                              \
        count++;                                                                                       \
    } while (0)
int main(void) {
    int count = 0;
    Action a;
    CHECK(instant("open Notepad", &a) && a.kind == OPEN_APP && a.id == 0);
    CHECK(instant("OPEN calculator", &a) && a.id == 1);
    CHECK(!instant("open cmd.exe", &a));
    CHECK(!instant("open notepad foo", &a));
    CHECK(instant("type Здравей", &a) && a.kind == TYPE_TEXT && !strcmp(a.value, "Здравей"));
    CHECK(!instant("type ", &a));
    CHECK(!instant("type text\nmore", &a));
    CHECK(!instant("press alt+f4", &a));
    CHECK(instant("scroll down", &a) && a.id == -1);
    CHECK(instant("scroll up", &a) && a.id == 1);
    CHECK(instant("press save", &a) && a.kind == KEY);
    CHECK(!instant("save everything", &a));
    CHECK(instant("select all", &a) && a.kind == KEY);
    for (int i = 0; shortcuts[i].name; i++)
        CHECK(shortcut(shortcuts[i].name) == i);
    CHECK(local_name("gemma4:e4b"));
    CHECK(local_name("qwen2.5:7b-instruct-q4_K_M"));
    CHECK(!local_name("model:ClOuD"));
    CHECK(!local_name("https://127.0.0.1:8080?url"));
    CHECK(!local_name("../file"));
    CHECK(!local_name(""));
#define PARSE(x) parse_action(x, 3, false, &a)
    CHECK(PARSE("{\"action\":\"click\",\"value\":3}") && a.kind == CLICK && a.id == 3);
    CHECK(!PARSE("{\"action\":\"click\",\"value\":0}"));
    CHECK(!PARSE("{\"action\":\"click\",\"value\":4}"));
    CHECK(!PARSE("{\"action\":\"click\",\"value\":1.5}"));
    CHECK(!PARSE("{\"action\":\"click\",\"value\":\"1\"}"));
    CHECK(!PARSE("{\"action\":\"click\",\"value\":1,\"auto\":true}"));
    CHECK(!PARSE("{\"action\":\"open\",\"value\":\"notepad\"}"));
    CHECK(!PARSE("{\"action\":\"type\",\"value\":\"a\\n\"}"));
    CHECK(!PARSE("{\"action\":\"type\",\"value\":\"a\\u0000yes\"}"));
    CHECK(!PARSE("{\"action\":\"key\",\"value\":\"win+r\"}"));
    CHECK(!PARSE("{\"action\":\"key\",\"value\":\"tab\"} trailing"));
    CHECK(PARSE("{\"action\":\"type\",\"value\":\"\\u0414\"}") && !strcmp(a.value, "Д"));
    CHECK(PARSE("{\"action\":\"reply\",\"value\":\"ok\"}") && a.kind == REPLY);
    CHECK(PARSE("{\"action\":\"scroll\",\"value\":\"up\"}") && a.kind == SCROLL);
    CHECK(PARSE("{\"action\":\"key\",\"value\":\"enter\"}") && a.kind == KEY);
#define POINT_JSON "{\"action\":\"point\",\"value\":[42,999]}"
    CHECK(!PARSE(POINT_JSON));
    CHECK(parse_action(POINT_JSON, 0, true, &a) && a.kind == VISUAL_CLICK && a.y == 999 && a.x == 42);
    CHECK(!parse_action("{\"action\":\"point\",\"value\":[1,1000]}", 0, true, &a));
    CHECK(!PARSE("[]"));
    CHECK(!PARSE(NULL));
    CHECK(!PARSE("null"));
    CHECK(!PARSE("{}"));
    CHECK(a.kind == INVALID);
    printf("Passed %d checks\n", count);
    return 0;
}
