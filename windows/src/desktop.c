#include "sky.h"
#include <uiautomationclient.h>
#include <shellapi.h>
static const GUID clsUI = {
    0xff48dba4, 0x60ef, 0x4201, {0xaa, 0x87, 0x54, 0x10, 0x3e, 0xef, 0x59, 0x4e}};
static const GUID iidUI = {
    0x30cbe57d, 0xd9d0, 0x452a, {0xab, 0x13, 0x7a, 0xc5, 0xac, 0x48, 0x25, 0xee}};
BOOL get_target(HWND w, Target *t) {
    Target x = {0};
    x.win = w;
    if (!w || !IsWindowVisible(w) || !GetWindowThreadProcessId(w, &x.pid) ||
        x.pid == GetCurrentProcessId())
        return FALSE;
    if (!GetWindowTextW(w, x.title, LEN(x.title)))
        return FALSE;
    wchar_t path[1024];
    DWORD n = LEN(path);
    HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, x.pid);
    if (!h)
        return FALSE;
    BOOL ok = QueryFullProcessImageNameW(h, 0, path, &n);
    CloseHandle(h);
    if (!ok)
        return FALSE;
    wchar_t *base = wcsrchr(path, L'\\');
    COPY(x.exe, base ? base + 1 : path);
    *t = x;
    return TRUE;
}
BOOL same_target(const Target *t) {
    Target now;
    return get_target(t->win, &now) && now.pid == t->pid && !wcscmp(now.title, t->title) &&
           !_wcsicmp(now.exe, t->exe);
}
static HWND focus_of(HWND w) {
    GUITHREADINFO gi = {sizeof(gi)};
    if (!GetGUIThreadInfo(GetWindowThreadProcessId(w, NULL), &gi))
        return NULL;
    return gi.hwndFocus;
}
typedef struct {
    Job *j;
    IUIAutomationTreeWalker *walk;
    int budget;
    ULONGLONG until;
} Scan;
static void walk_tree(Scan *s, IUIAutomationElement *root, int depth) {
    Job *j = s->j;
    if (depth > 18 || s->budget <= 0 || !active(j))
        return;
    IUIAutomationElement *e = NULL;
    IUIAutomationTreeWalker_GetFirstChildElement(s->walk, root, &e);
    while (e && j->count < MAX_CONTROLS && --s->budget > 0 && GetTickCount64() < s->until &&
           active(j)) {
        BOOL secret = TRUE, hidden = TRUE, enabled = FALSE;
        IUIAutomationElement_get_CurrentIsPassword(e, &secret);
        IUIAutomationElement_get_CurrentIsOffscreen(e, &hidden);
        IUIAutomationElement_get_CurrentIsEnabled(e, &enabled);
        if (!secret) {
            RECT r, inter;
            if (!hidden && enabled &&
                SUCCEEDED(IUIAutomationElement_get_CurrentBoundingRectangle(e, &r)) &&
                IntersectRect(&inter, &r, &j->window)) {
                BSTR name = NULL;
                if (SUCCEEDED(IUIAutomationElement_get_CurrentName(e, &name)) && name && *name) {
                    Control *c = &j->items[j->count++];
                    c->box = inter;
                    COPY(c->name, name);
                    IUIAutomationElement_get_CurrentControlType(e, &c->role);
                }
                SysFreeString(name);
            }
            walk_tree(s, e, depth + 1);
        }
        IUIAutomationElement *next = NULL;
        IUIAutomationTreeWalker_GetNextSiblingElement(s->walk, e, &next);
        DROP(e);
        e = next;
    }
    DROP(e);
}
void observe(Job *j) {
    HWND w = j->target.win;
    GetWindowRect(w, &j->window);
    j->focus = focus_of(w);
    IUIAutomation *u = NULL;
    IUIAutomationElement *root = NULL;
    IUIAutomationTreeWalker *tw = NULL;
    if (SUCCEEDED(CoCreateInstance(&clsUI, NULL, CLSCTX_INPROC_SERVER, &iidUI, (void **)&u)) &&
        SUCCEEDED(IUIAutomation_ElementFromHandle(u, w, &root)) && root &&
        SUCCEEDED(IUIAutomation_get_ControlViewWalker(u, &tw)) && tw) {
        Scan s = {j, tw, 500, GetTickCount64() + 3500};
        walk_tree(&s, root, 0);
    }
    DROP(tw);
    DROP(root);
    DROP(u);
}
static BOOL visible(Job *j, POINT p) {
    return PtInRect(&j->window, p) && GetAncestor(WindowFromPoint(p), GA_ROOT) == j->target.win;
}
static BOOL fingerprint(Job *j, BOOL compare) {
    HDC dc = GetDC(NULL);
    if (!dc)
        return FALSE;
    BOOL ok = TRUE;
    for (int i = 0; i < 9; i++) {
        COLORREF c = GetPixel(dc, j->point.x + (i % 3 - 1) * 6, j->point.y + (i / 3 - 1) * 6);
        if (c == CLR_INVALID || (compare && c != j->sample[i]))
            ok = FALSE;
        if (!compare)
            j->sample[i] = c;
    }
    ReleaseDC(NULL, dc);
    return ok;
}
void describe(Job *j) {
    Action *a = &j->action;
    wchar_t text[1800] = {0};
    size_t n = LEN(j->message);
    if (!wide(a->value, text, LEN(text))) {
        a->kind = INVALID;
        COPY(j->message, L"Invalid model text.");
        return;
    }
    switch (a->kind) {
    case OPEN_APP:
        wide(apps[a->id], text, LEN(text));
        swprintf(j->message, n, L"Open %ls", text);
        break;
    case TYPE_TEXT:
        swprintf(j->message, n, L"Type “%ls”", text);
        break;
    case SCROLL:
        COPY(j->message, a->id > 0 ? L"Scroll up" : L"Scroll down");
        break;
    case KEY:
        wide(shortcuts[a->id].name, text, LEN(text));
        swprintf(j->message, n, L"Press %ls", text);
        break;
    case REPLY:
        COPY(j->message, text);
        break;
    case CLICK:
    case VISUAL_CLICK: {
        RECT r = j->window;
        if (a->kind == CLICK) {
            Control *c = &j->items[a->id - 1];
            r = c->box;
            j->point = (POINT){(r.left + r.right) / 2, (r.top + r.bottom) / 2};
            swprintf(j->message, n, L"Click “%ls” at (%ld, %ld)", c->name, j->point.x, j->point.y);
        } else {
            j->point = (POINT){r.left + MulDiv(r.right - r.left, a->x, 1000),
                               r.top + MulDiv(r.bottom - r.top, a->y, 1000)};
            swprintf(j->message, n, L"Click the marked location at (%ld, %ld)", j->point.x, j->point.y);
        }
        if (!visible(j, j->point) || !fingerprint(j, FALSE)) {
            a->kind = INVALID;
            COPY(j->message, L"Target is covered. Move Skyfall or bring the window forward and retry.");
        }
        break;
    }
    default:
        break;
    }
}
static void addkey(INPUT *in, int *n, WORD vk, WORD scan, DWORD flags) {
    INPUT *p = &in[(*n)++];
    p->type = INPUT_KEYBOARD;
    p->ki.wVk = vk;
    p->ki.wScan = scan;
    p->ki.dwFlags = flags;
}
static BOOL launch(int index) {
    const wchar_t *names[] = {L"notepad.exe", L"calc.exe", L"explorer.exe", L"mspaint.exe"};
    wchar_t path[MAX_PATH + 32];
    UINT n = index == 2 ? GetWindowsDirectoryW(path, MAX_PATH) : GetSystemDirectoryW(path, MAX_PATH);
    if (!n || n >= MAX_PATH)
        return FALSE;
    wcscat(path, L"\\");
    wcscat(path, names[index]);
    return (INT_PTR)ShellExecuteW(NULL, L"open", path, NULL, NULL, SW_SHOWNORMAL) > 32;
}
BOOL perform(Job *j) {
    Action *a = &j->action;
    HWND w = j->target.win;
    if (!active(j))
        return FALSE;
    if (a->kind == OPEN_APP)
        return launch(a->id);
    if (!same_target(&j->target) || IsIconic(w))
        return FALSE;
    if (GetForegroundWindow() != w)
        SetForegroundWindow(w);
    if (GetForegroundWindow() != w || !same_target(&j->target))
        return FALSE;
    if ((GetAsyncKeyState(VK_CONTROL) | GetAsyncKeyState(VK_SHIFT) | GetAsyncKeyState(VK_MENU) |
         GetAsyncKeyState(VK_LWIN) | GetAsyncKeyState(VK_RWIN)) &
        0x8000)
        return FALSE;
    INPUT in[3600] = {0};
    int n = 0;
    if (a->kind == KEY || a->kind == TYPE_TEXT) {
        if (!j->focus || focus_of(w) != j->focus)
            return FALSE;
        if (a->kind == KEY) {
            Shortcut k = shortcuts[a->id];
            if (k.mod)
                addkey(in, &n, (WORD)k.mod, 0, 0);
            DWORD ext = k.key >= VK_PRIOR && k.key <= VK_DOWN ? KEYEVENTF_EXTENDEDKEY : 0;
            addkey(in, &n, (WORD)k.key, 0, ext);
            addkey(in, &n, (WORD)k.key, 0, ext | KEYEVENTF_KEYUP);
            if (k.mod)
                addkey(in, &n, (WORD)k.mod, 0, KEYEVENTF_KEYUP);
        } else {
            wchar_t text[1800];
            if (!wide(a->value, text, LEN(text)))
                return FALSE;
            for (int i = 0; text[i]; i++) {
                addkey(in, &n, 0, text[i], KEYEVENTF_UNICODE);
                addkey(in, &n, 0, text[i], KEYEVENTF_UNICODE | KEYEVENTF_KEYUP);
            }
        }
    } else if (a->kind == SCROLL || a->kind == CLICK || a->kind == VISUAL_CLICK) {
        RECT r;
        if (!GetWindowRect(w, &r) || !EqualRect(&r, &j->window))
            return FALSE;
        POINT p = j->point;
        if (a->kind == SCROLL)
            p = (POINT){(r.left + r.right) / 2, (r.top + r.bottom) / 2};
        if (!visible(j, p) || (a->kind != SCROLL && !fingerprint(j, TRUE)))
            return FALSE;
        if (!SetCursorPos(p.x, p.y))
            return FALSE;
        POINT now;
        if (!GetCursorPos(&now) || now.x != p.x || now.y != p.y || !visible(j, p))
            return FALSE;
        in[0].type = INPUT_MOUSE;
        if (a->kind == SCROLL) {
            in[0].mi.dwFlags = MOUSEEVENTF_WHEEL;
            in[0].mi.mouseData = (DWORD)(a->id * 3 * WHEEL_DELTA);
            n = 1;
        } else {
            in[0].mi.dwFlags = MOUSEEVENTF_LEFTDOWN;
            in[1].type = INPUT_MOUSE;
            in[1].mi.dwFlags = MOUSEEVENTF_LEFTUP;
            n = 2;
        }
    } else
        return FALSE;
    return active(j) && GetForegroundWindow() == w && SendInput((UINT)n, in, sizeof(INPUT)) == (UINT)n;
}
void preview(Job *j) {
    static HWND ring;
    if (!ring) {
        WNDCLASSW cls = {0};
        cls.hInstance = GetModuleHandleW(NULL);
        cls.lpfnWndProc = DefWindowProcW;
        cls.lpszClassName = L"Skyfall.Preview";
        cls.hbrBackground = CreateSolidBrush(RGB(0, 115, 255));
        RegisterClassW(&cls);
        ring = CreateWindowExW(
            WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE,
            cls.lpszClassName, L"", WS_POPUP, 0, 0, 46, 46, NULL, NULL, GetModuleHandleW(NULL), NULL);
        HRGN outer = CreateEllipticRgn(0, 0, 46, 46), inner = CreateEllipticRgn(5, 5, 41, 41);
        CombineRgn(outer, outer, inner, RGN_DIFF);
        DeleteObject(inner);
        SetWindowRgn(ring, outer, FALSE);
        SetLayeredWindowAttributes(ring, 0, 235, LWA_ALPHA);
    }
    if (j && (j->action.kind == CLICK || j->action.kind == VISUAL_CLICK))
        SetWindowPos(ring, HWND_TOPMOST, j->point.x - 23, j->point.y - 23, 46, 46,
                     SWP_SHOWWINDOW | SWP_NOACTIVATE);
    else
        ShowWindow(ring, SW_HIDE);
}
