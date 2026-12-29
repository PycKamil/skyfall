#include "sky.h"
#include <shellapi.h>
#include <windowsx.h>
#include <process.h>
#define WIDTH 676
#define BAR 74
#define CARD 234
#define GAP 12
#define BLUE 0x1265df
#define INK 0x172239
#define MUTED 0x506178
#define WHITE 0xffffff
#define B(x, y, w, h) ((Box){(float)(x), (float)(y), (float)(w), (float)(h)})
enum Phase { READY, LISTEN, BUSY, ASK, RESULT, SETTLE };
enum Button { NONE, LOGO, TARGET, MIC, SEND, CLOSE_CARD, ALLOW, SHOW, DETAIL, STOP, SETTINGS, RETRY };
static enum Phase state;
static HWND win, edit;
static HINSTANCE instance;
static WNDPROC oldEdit;
static HFONT font;
static float scale = 1;
static int top, hover, down;
static BOOL vision, spoken, showOnly, pinned, reviewed, registered[3], modal;
static Target selected, choices[80];
static int choiceCount;
static Job *current;
static wchar_t model[112] = L"gemma4:e4b", status[1900], task[401];
static char history[4096];
static int step;
static NOTIFYICONDATAW tray;
static UINT trayRestart;
volatile LONG generation;
static volatile LONG workers;
/* Workers publish pointers privately. Untrusted window messages only wake the UI. */
static PVOID volatile pending[2];
static int px(int d) { return (int)(d * scale + 0.5f); }
static BOOL card(void) { return state != READY && state != LISTEN; }
static void paint_again(void) { InvalidateRect(win, NULL, FALSE); }
static void layout(BOOL reset) {
    RECT r;
    GetWindowRect(win, &r);
    top = card() ? CARD + GAP : 0;
    int width = px(WIDTH), height = px(top + BAR);
    MONITORINFO m = {sizeof(m)};
    GetMonitorInfoW(MonitorFromWindow(win, MONITOR_DEFAULTTONEAREST), &m);
    RECT a = m.rcWork;
    int x = reset ? (a.left + a.right - width) / 2 : r.left,
        y = reset ? a.bottom - height - px(26) : r.bottom - height;
    x = max(a.left, min(x, a.right - width));
    y = max(a.top, min(y, a.bottom - height));
    SetWindowPos(win, HWND_TOPMOST, x, y, width, height, SWP_NOACTIVATE);
    HRGN region = CreateRoundRectRgn(0, px(top), width + 1, height + 1, px(44), px(44));
    if (top) {
        HRGN c = CreateRoundRectRgn(0, 0, width + 1, px(CARD) + 1, px(44), px(44));
        CombineRgn(region, region, c, RGN_OR);
        DeleteObject(c);
    }
    SetWindowRgn(win, region, TRUE);
    MoveWindow(edit, px(74), px(top + 24), px(316), px(29), TRUE);
    ShowWindow(edit, state == READY || state == RESULT ? SW_SHOWNA : SW_HIDE);
    paint_again();
}
static Box buttons[RETRY + 1];
static void button(int id, Box b, const wchar_t *s, int icon, int primary) {
    buttons[id] = b;
    unsigned bg = primary ? BLUE : 0xe9eff7, fg = primary ? WHITE : INK;
    if (hover == id)
        bg = primary ? 0x0c50bb : 0xd9e6f9;
    if (id == STOP) {
        bg = hover == id ? 0xf9c6c6 : 0xffe6e5;
        fg = 0xb33637;
    }
    fill(b, 11, bg);
    label(b, s, icon ? 17 : 14, fg, CENTER | (icon ? ICON : BOLD));
}
static int hit(LPARAM l) {
    float x = GET_X_LPARAM(l) / scale, y = GET_Y_LPARAM(l) / scale;
    for (int i = 1; i <= RETRY; i++) {
        Box b = buttons[i];
        if (b.w && x >= b.x && x < b.x + b.w && y >= b.y && y < b.y + b.h)
            return i;
    }
    return NONE;
}
static void draw(void) {
    if (!begin_frame(win, scale)) {
        HDC dc = GetDC(win);
        TextOutW(dc, 8, 6, L"DirectX unavailable", 19);
        ReleaseDC(win, dc);
        return;
    }
    memset(buttons, 0, sizeof(buttons));
    fill(B(0, top, WIDTH, BAR), 22, WHITE);
    buttons[LOGO] = B(9, top + 9, 52, 56);
    fill(B(16, top + 17, 40, 40), 20, 0x102e6c);
    fill(B(21, top + 22, 30, 30), 15, 0x174ca7);
    label(B(16, top + 15, 40, 40), L"\x2726", 25, WHITE, CENTER);
    fill(B(64, top + 16, 1, 42), 0xd, 0xdbe3ef);
    if (state == LISTEN || state == BUSY || state == SETTLE || state == ASK) {
        label(B(78, top + 11, 312, 43),
              state == LISTEN   ? L"Listening for one request…"
              : state == ASK    ? L"Waiting for your decision"
              : state == SETTLE ? L"Checking the result…"
                                : L"Understanding the request…",
              16, INK, BOLD);
        fill(B(78, top + 54, 298, 3), 1, 0xe2e9f4);
        fill(B(78 + (state == ASK ? 0 : (GetTickCount64() / 8) % 221), top + 54,
               state == ASK ? 298 : 76, 3),
             1, BLUE);
    } else
        button(SEND, B(398, top + 17, 40, 40), L"\xe72a", 1, 1);
    if (state == READY || state == RESULT) {
        Box target = B(448, top + 12, 164, 50);
        buttons[TARGET] = target;
        fill(target, 13, hover == TARGET ? 0xdfeafa : 0xeff3f8);
        label(B(461, top + 16, 128, 18), pinned ? L"PINNED WINDOW" : L"TARGET", 11, BLUE, BOLD);
        label(B(461, top + 32, 128, 24), selected.win ? selected.exe : L"Pick a window", 14, INK, BOLD);
        label(B(586, top + 13, 22, 47), L"\xe70d", 12, INK, CENTER | ICON);
        button(MIC, B(622, top + 17, 38, 40), L"\xe720", 1, 0);
    } else if (state == LISTEN)
        button(STOP, B(552, top + 17, 103, 40), L"Stop", 0, 0);
    else {
        label(B(400, top + 15, 171, 45), selected.exe, 14, MUTED, CENTER | BOLD);
        button(STOP, B(573, top + 17, 86, 40), L"Stop", 0, 0);
    }
    if (card()) {
        fill(B(0, 0, WIDTH, CARD), 22, 0xfafcff);
        fill(B(20, 18, 34, 34), 10, 0xddeaff);
        label(B(20, 18, 34, 34), L"\xe8bd", 16, BLUE, ICON | CENTER);
        label(B(65, 13, 540, 41), *task ? task : L"Skyfall", 18, INK, BOLD);
        button(CLOSE_CARD, B(624, 17, 32, 32), L"\xe711", 1, 0);
        int stage = state == BUSY ? 0 : state == ASK ? 1 : 2;
        for (int i = 0; i < 3; i++) {
            int x = 30 + i * 213;
            fill(B(x, 64, 188, 4), 2, i <= stage ? BLUE : 0xdce5f1);
            label(B(x, 70, 188, 22),
                  i == 0   ? L"Understand"
                  : i == 1 ? L"Review"
                           : L"Result",
                  12, i <= stage ? BLUE : MUTED, BOLD);
        }
        label(B(30, 99, 618, 52), status, 17, INK, WRAP);
        wchar_t sub[512];
        if (current && current->target.win && current->action.kind != OPEN_APP)
            swprintf(sub, LEN(sub), L"Step %d   /   %ls   ·   %ls", step + 1, current->target.exe,
                     current->target.title);
        else
            COPY(sub, vision ? L"Local only   ·   Window vision enabled"
                             : L"Local only   ·   Window vision off");
        label(B(30, 149, 615, 23), sub, 13, MUTED, 0);
        fill(B(25, 177, 626, 1), 0, 0xe4eaf3);
        button(DETAIL, B(25, 187, 94, 34), L"Details", 0, 0);
        if (state == ASK) {
            button(SHOW, B(357, 187, 135, 34), L"Just show me", 0, 0);
            if (!showOnly)
                button(ALLOW, B(502, 187, 148, 34), reviewed ? L"Allow once" : L"Review full text", 0,
                       1);
        } else if (state == RESULT) {
            button(SETTINGS, B(130, 187, 98, 34), L"Settings", 0, 0);
            if (*task && wcscmp(task, L"Unavailable shortcuts") &&
                wcsncmp(task, L"Unavailable shortcuts ", 22))
                button(RETRY, B(526, 187, 124, 34), L"Try again", 0, 0);
        } else
            label(B(368, 184, 275, 37), L"Ctrl + Alt + Esc to stop", 14, MUTED, CENTER);
    }
    end_frame();
}
static void cancel(void) {
    InterlockedIncrement(&generation);
    KillTimer(win, 2);
    KillTimer(win, 3);
    voice_stop();
    preview(NULL);
    free(current);
    current = NULL;
    state = READY;
    step = 0;
    history[0] = 0;
}
static void result(const wchar_t *msg) {
    state = RESULT;
    COPY(status, msg);
    layout(FALSE);
}
static void pick_foreground(void) {
    if (!pinned) {
        Target t;
        if (get_target(GetForegroundWindow(), &t))
            selected = t;
    }
}
static void open_bar(void) {
    pick_foreground();
    ShowWindow(win, SW_SHOW);
    SetForegroundWindow(win);
    if (state == READY || state == RESULT) {
        SetFocus(edit);
        SendMessageW(edit, EM_SETSEL, 0, -1);
    }
}
static unsigned __stdcall worker(void *param) {
    Job *j = param;
    HRESULT hr = CoInitializeEx(NULL, COINIT_MULTITHREADED);
    if (SUCCEEDED(hr)) {
        plan(j);
        CoUninitialize();
    } else
        COPY(j->message, L"COM initialization failed.");
    BOOL sent = FALSE;
    for (int i = 0; i < 2 && active(j); i++) {
        if (!InterlockedCompareExchangePointer(&pending[i], j, NULL)) {
            if (PostMessageW(j->owner, WM_PLAN, i, 0)) {
                sent = TRUE;
                break;
            }
            InterlockedCompareExchangePointer(&pending[i], NULL, j);
            break;
        }
    }
    if (!sent)
        free(j);
    InterlockedDecrement(&workers);
    return 0;
}
static void start_plan(void) {
    if (InterlockedCompareExchange(&workers, 0, 0) >= 2) {
        result(L"Two cancelled requests are still finishing. Try again shortly.");
        return;
    }
    Job *j = calloc(1, sizeof(Job));
    if (!j) {
        result(L"Not enough memory.");
        return;
    }
    j->owner = win;
    j->target = selected;
    j->serial = InterlockedIncrement(&generation);
    j->vision = vision;
    j->step = step;
    COPY(j->request, task);
    COPY(j->model, model);
    strcpy(j->previous, history);
    state = BUSY;
    COPY(status, L"Reading the selected window and preparing the next step…");
    layout(FALSE);
    InterlockedIncrement(&workers);
    uintptr_t thread = _beginthreadex(NULL, 0, worker, j, 0, NULL);
    if (thread)
        CloseHandle((HANDLE)thread);
    else {
        InterlockedDecrement(&workers);
        free(j);
        result(L"Could not start the planner.");
    }
}
static void submit(void) {
    wchar_t input[401];
    GetWindowTextW(edit, input, LEN(input));
    if (!*input)
        return;
    cancel();
    COPY(task, input);
    SetWindowTextW(edit, L"");
    if (!_wcsicmp(task, L"stop")) {
        result(L"Stopped.");
        return;
    }
    if (selected.win) {
        Target now;
        if (get_target(selected.win, &now) && now.pid == selected.pid)
            selected = now;
        else
            selected = (Target){0};
    }
    start_plan();
}
static void receive(Job *j) {
    if (!active(j) || state != BUSY) {
        free(j);
        return;
    }
    current = j;
    if (j->action.kind == INVALID || j->action.kind == REPLY) {
        result(j->message);
        if (spoken && j->action.kind == REPLY)
            speak(status);
        return;
    }
    reviewed = wcslen(j->message) <= 55 && j->action.kind != TYPE_TEXT;
    state = ASK;
    COPY(status, j->message);
    layout(FALSE);
    preview(j);
}
static void approve(void) {
    if (state != ASK || !current || !reviewed || showOnly || modal)
        return;
    Job *j = current;
    preview(NULL);
    if (!perform(j)) {
        result(L"Action stopped. Check the target window, focus and permissions.");
        return;
    }
    if (!j->modelUsed || step >= 5) {
        result(step >= 5 ? L"Six-step limit reached. Check the result before continuing."
                         : L"Action sent. Check the result in the target window.");
        return;
    }
    char summary[7800];
    if (!utf8(j->message, summary, sizeof(summary)) ||
        strlen(history) + strlen(summary) + 2 >= sizeof(history)) {
        result(L"Action sent. History limit reached.");
        return;
    }
    strcat(history, summary);
    strcat(history, "\n");
    state = SETTLE;
    COPY(status, L"Waiting for the target window to update…");
    layout(FALSE);
    SetTimer(win, 2, 900, NULL);
}

static void preferences(BOOL save) {
    HKEY key;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\SkyfallWindows", 0, NULL, 0,
                        KEY_READ | KEY_WRITE, NULL, &key, NULL) != ERROR_SUCCESS)
        return;
    DWORD flags = vision | (spoken << 1) | (showOnly << 2);
    if (save) {
        RegSetValueExW(key, L"Model", 0, REG_SZ, (BYTE *)model,
                       (lstrlenW(model) + 1) * sizeof(wchar_t));
        RegSetValueExW(key, L"Options", 0, REG_DWORD, (BYTE *)&flags, sizeof(flags));
    } else {
        DWORD n = sizeof(model);
        RegGetValueW(key, NULL, L"Model", RRF_RT_REG_SZ, NULL, model, &n);
        n = sizeof(flags);
        RegGetValueW(key, NULL, L"Options", RRF_RT_REG_DWORD, NULL, &flags, &n);
        vision = (flags & 1) != 0;
        spoken = (flags & 2) != 0;
        showOnly = (flags & 4) != 0;
    }
    RegCloseKey(key);
}
static INT_PTR CALLBACK dialog(HWND d, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_INITDIALOG) {
        SetWindowPos(d, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
        if (lp) {
            SetDlgItemTextW(d, 111, (LPCWSTR)lp);
            SendDlgItemMessageW(d, 111, EM_SETSEL, 0, 0);
        } else {
            SendDlgItemMessageW(d, 101, EM_SETLIMITTEXT, 110, 0);
            SetDlgItemTextW(d, 101, model);
            CheckDlgButton(d, 102, vision);
            CheckDlgButton(d, 103, spoken);
            CheckDlgButton(d, 104, showOnly);
        }
        return TRUE;
    }
    if (msg == WM_COMMAND && (LOWORD(wp) == IDOK || LOWORD(wp) == IDCANCEL)) {
        if (LOWORD(wp) == IDOK && GetDlgItem(d, 101)) {
            wchar_t name[112];
            char m[512];
            GetDlgItemTextW(d, 101, name, LEN(name));
            if (!utf8(name, m, sizeof(m)) || !local_name(m)) {
                MessageBoxW(d, L"Enter a local model name, for example gemma4:e4b.", L"Skyfall", MB_OK);
                return TRUE;
            }
            COPY(model, name);
            vision = IsDlgButtonChecked(d, 102);
            spoken = IsDlgButtonChecked(d, 103);
            showOnly = IsDlgButtonChecked(d, 104);
            preferences(TRUE);
        }
        EndDialog(d, LOWORD(wp));
        return TRUE;
    }
    return FALSE;
}
static void details(BOOL settings) {
    if (modal)
        return;
    modal = TRUE;
    wchar_t buffer[4000];
    swprintf(buffer, LEN(buffer), L"%ls\r\n\r\n%ls\r\n\r\n%ls\r\n%ls", task, status,
             current ? current->target.exe : L"", current ? current->target.title : L"");
    LONG before = generation;
    INT_PTR ret = DialogBoxParamW(instance, MAKEINTRESOURCEW(settings ? 100 : 110), win, dialog,
                                  settings ? 0 : (LPARAM)buffer);
    if (!settings && ret == IDOK && before == generation && state == ASK)
        reviewed = TRUE;
    modal = FALSE;
    paint_again();
}
static BOOL CALLBACK add_window(HWND w, LPARAM menu) {
    if (choiceCount == LEN(choices))
        return FALSE;
    if (IsIconic(w) || (GetWindowLongPtrW(w, GWL_EXSTYLE) & WS_EX_TOOLWINDOW))
        return TRUE;
    Target t;
    if (!get_target(w, &t))
        return TRUE;
    choices[choiceCount] = t;
    wchar_t line[400];
    swprintf(line, LEN(line), L"%ls  ·  %.74ls", t.exe, t.title);
    for (wchar_t *p = line; *p; p++)
        if (*p == L'&')
            *p = L' ';
    AppendMenuW((HMENU)menu, MF_STRING | (w == selected.win ? MF_CHECKED : 0), 1000 + choiceCount++,
                line);
    return TRUE;
}
static void listen(void) {
    if (state == LISTEN) {
        cancel();
        layout(FALSE);
        return;
    }
    pick_foreground();
    cancel();
    ShowWindow(win, SW_SHOWNOACTIVATE);
    task[0] = 0;
    if (voice_start(win)) {
        state = LISTEN;
        layout(FALSE);
        SetTimer(win, 3, 20000, NULL);
    } else
        result(L"Speech unavailable. Check your Windows desktop speech recognizer and microphone.");
}
static void stop_all(void) {
    cancel();
    task[0] = 0;
    layout(FALSE);
}
static void menu(BOOL windows) {
    if (modal)
        return;
    HMENU popup = CreatePopupMenu();
    if (windows) {
        choiceCount = 0;
        AppendMenuW(popup, MF_STRING | (!pinned ? MF_CHECKED : 0), 1, L"Follow active window");
        AppendMenuW(popup, MF_SEPARATOR, 0, NULL);
        EnumWindows(add_window, (LPARAM)popup);
    } else {
        AppendMenuW(popup, MF_STRING, 2, L"Type a request\tCtrl+Space");
        AppendMenuW(popup, MF_STRING, 3, L"Voice input\tCtrl+Alt+V");
        AppendMenuW(popup, MF_STRING, 4, L"Stop\tCtrl+Alt+Esc");
        AppendMenuW(popup, MF_SEPARATOR, 0, NULL);
        AppendMenuW(popup, MF_STRING, 5, L"Settings…");
        AppendMenuW(popup, MF_STRING, 6, L"Reset position");
        AppendMenuW(popup, MF_STRING, 7, IsWindowVisible(win) ? L"Hide bar" : L"Show bar");
        AppendMenuW(popup, MF_STRING, 8, L"Quit Skyfall");
    }
    POINT pt;
    GetCursorPos(&pt);
    SetForegroundWindow(win);
    int id = TrackPopupMenu(popup, TPM_RETURNCMD | TPM_RIGHTBUTTON, pt.x, pt.y, 0, win, NULL);
    DestroyMenu(popup);
    PostMessageW(win, WM_NULL, 0, 0);
    if (id >= 1000 && id < 1000 + choiceCount) {
        pinned = TRUE;
        selected = choices[id - 1000];
        open_bar();
    }
    switch (id) {
    case 1:
        pinned = FALSE;
        break;
    case 2:
        stop_all();
        open_bar();
        break;
    case 3:
        listen();
        break;
    case 4:
        stop_all();
        break;
    case 5:
        stop_all();
        ShowWindow(win, SW_SHOW);
        details(TRUE);
        break;
    case 6:
        layout(TRUE);
        ShowWindow(win, SW_SHOW);
        break;
    case 7:
        if (IsWindowVisible(win)) {
            stop_all();
            ShowWindow(win, SW_HIDE);
        } else
            open_bar();
        break;
    case 8:
        DestroyWindow(win);
        break;
    }
    paint_again();
}
static void action(int id) {
    switch (id) {
    case LOGO:
        menu(FALSE);
        break;
    case TARGET:
        menu(TRUE);
        break;
    case SETTINGS:
        details(TRUE);
        break;
    case MIC:
        listen();
        break;
    case SEND:
        submit();
        break;
    case CLOSE_CARD:
    case STOP:
        stop_all();
        break;
    case DETAIL:
        details(FALSE);
        break;
    case RETRY:
        SetWindowTextW(edit, task);
        submit();
        break;
    case ALLOW: {
        INPUT_MESSAGE_SOURCE source = {0};
        if (!GetCurrentInputMessageSource(&source) || source.originId != IMO_HARDWARE) {
            MessageBeep(MB_ICONWARNING);
            return;
        }
        if (!reviewed)
            details(FALSE);
        else
            approve();
        break;
    }
    case SHOW:
        if (state == ASK) {
            preview(current);
            state = RESULT;
            layout(FALSE);
        }
        break;
    }
}
static LRESULT CALLBACK edit_proc(HWND w, UINT m, WPARAM wp, LPARAM lp) {
    if (m == WM_KEYDOWN && wp == VK_RETURN) {
        submit();
        return 0;
    }
    if (m == WM_KEYDOWN && wp == VK_ESCAPE) {
        SendMessageW(win, m, wp, lp);
        return 0;
    }
    if (m == WM_CHAR && (wp == VK_RETURN || wp == VK_ESCAPE))
        return 0;
    return CallWindowProcW(oldEdit, w, m, wp, lp);
}
static void set_font(void) {
    HFONT f = CreateFontW(-px(17), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0,
                          CLEARTYPE_QUALITY, 0, L"Segoe UI");
    SendMessageW(edit, WM_SETFONT, (WPARAM)f, TRUE);
    if (font)
        DeleteObject(font);
    font = f;
}
static LRESULT CALLBACK window_proc(HWND w, UINT m, WPARAM wp, LPARAM lp) {
    if (m == trayRestart && trayRestart) {
        Shell_NotifyIconW(NIM_ADD, &tray);
        return 0;
    }
    switch (m) {
    case WM_ERASEBKGND:
        return 1;
    case WM_PAINT: {
        PAINTSTRUCT ps;
        BeginPaint(w, &ps);
        if (edit)
            draw();
        EndPaint(w, &ps);
        return 0;
    }
    case WM_DPICHANGED:
        if (edit) {
            scale = HIWORD(wp) / 96.f;
            set_font();
            RECT *r = (RECT *)lp;
            SetWindowPos(w, NULL, r->left, r->top, r->right - r->left, r->bottom - r->top,
                         SWP_NOZORDER | SWP_NOACTIVATE);
            layout(FALSE);
        }
        return 0;
    case WM_CTLCOLOREDIT:
        SetTextColor((HDC)wp, RGB(23, 34, 57));
        SetBkColor((HDC)wp, RGB(255, 255, 255));
        return (LRESULT)GetStockObject(WHITE_BRUSH);
    case WM_MOUSEMOVE: {
        int h = hit(lp);
        if (h != hover) {
            hover = h;
            paint_again();
        }
        TRACKMOUSEEVENT t = {sizeof(t), TME_LEAVE, w, 0};
        TrackMouseEvent(&t);
        SetCursor(LoadCursorW(NULL, h ? IDC_HAND : IDC_ARROW));
        return 0;
    }
    case WM_MOUSELEAVE:
        hover = 0;
        paint_again();
        return 0;
    case WM_MOUSEACTIVATE: {
        POINT p;
        GetCursorPos(&p);
        ScreenToClient(w, &p);
        if (hit(MAKELPARAM(p.x, p.y)) != NONE)
            return MA_NOACTIVATE;
        break;
    }
    case WM_LBUTTONDOWN:
        down = hit(lp);
        if (down)
            SetCapture(w);
        else
            SendMessageW(w, WM_NCLBUTTONDOWN, HTCAPTION, 0);
        return 0;
    case WM_LBUTTONUP: {
        int id = down;
        down = 0;
        ReleaseCapture();
        if (id && hit(lp) == id)
            action(id);
        return 0;
    }
    case WM_CAPTURECHANGED:
        down = 0;
        return 0;
    case WM_RBUTTONUP:
        menu(FALSE);
        return 0;
    case WM_KEYDOWN:
        if (wp == VK_ESCAPE) {
            if (state == READY)
                ShowWindow(win, SW_HIDE);
            else
                stop_all();
        }
        return 0;
    case WM_HOTKEY:
        if (wp == 3) {
            stop_all();
            return 0;
        }
        if (!modal) {
            if (wp == 1) {
                stop_all();
                open_bar();
            } else
                listen();
        }
        return 0;
    case WM_PLAN:
        if (wp < 2) {
            Job *j = InterlockedExchangePointer(&pending[wp], NULL);
            if (j)
                receive(j);
        }
        return 0;
    case WM_VOICE: {
        wchar_t text[401];
        if (state == LISTEN && voice_text(text, LEN(text))) {
            SetWindowTextW(edit, text);
            submit();
        }
        return 0;
    }
    case WM_TRAY:
        if (!modal && lp == WM_LBUTTONUP) {
            stop_all();
            open_bar();
        } else if (lp == WM_RBUTTONUP)
            menu(FALSE);
        return 0;
    case WM_TIMER:
        if (wp == 1) {
            if (state == BUSY || state == LISTEN || state == SETTLE)
                paint_again();
            else if ((state == READY || state == RESULT) && !pinned) {
                HWND before = selected.win;
                pick_foreground();
                if (before != selected.win)
                    paint_again();
            }
        } else if (wp == 2 && state == SETTLE) {
            KillTimer(w, 2);
            Target next;
            if (!get_target(selected.win, &next) || next.pid != selected.pid ||
                GetForegroundWindow() != selected.win) {
                result(L"Window changed. Stopped before the next step.");
                return 0;
            }
            selected = next;
            free(current);
            current = NULL;
            step++;
            start_plan();
        } else if (wp == 3 && state == LISTEN) {
            cancel();
            result(L"No speech detected. Check the microphone or type a request.");
        }
        return 0;
    case WM_CLOSE:
        stop_all();
        ShowWindow(w, SW_HIDE);
        return 0;
    case WM_DESTROY:
        cancel();
        speech_exit();
        Shell_NotifyIconW(NIM_DELETE, &tray);
        for (int i = 1; i <= 3; i++)
            UnregisterHotKey(w, i);
        close_graphics();
        DeleteObject(font);
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(w, m, wp, lp);
}
int WINAPI wWinMain(HINSTANCE h, HINSTANCE prev, LPWSTR cmd, int show) {
    (void)prev;
    (void)cmd;
    (void)show;
    if (FAILED(CoInitializeEx(NULL, COINIT_APARTMENTTHREADED)))
        return 1;
    instance = h;
    preferences(FALSE);
    pick_foreground();
    WNDCLASSW c = {0};
    c.hInstance = h;
    c.lpszClassName = L"Skyfall.Local.Win32";
    c.lpfnWndProc = window_proc;
    c.hCursor = LoadCursorW(NULL, IDC_ARROW);
    c.hIcon = LoadIconW(h, MAKEINTRESOURCEW(1));
    BOOL testing = !wcscmp(cmd, L"--self-test");
    HWND existing = testing ? NULL : FindWindowW(c.lpszClassName, L"Skyfall");
    if (existing) {
        ShowWindow(existing, SW_SHOW);
        SetForegroundWindow(existing);
        CoUninitialize();
        return 0;
    }
    if (!RegisterClassW(&c))
        return 2;
    win = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW, c.lpszClassName, L"Skyfall",
                          WS_POPUP | WS_CLIPCHILDREN, 0, 0, WIDTH, BAR, NULL, NULL, h, NULL);
    if (!win)
        return 3;
    if (testing) {
        BOOL ok = FindResourceW(h, MAKEINTRESOURCEW(100), RT_DIALOG) &&
                  FindResourceW(h, MAKEINTRESOURCEW(110), RT_DIALOG) && graphics_test(win);
        close_graphics();
        CoUninitialize();
        return ok ? 0 : 5;
    }
    scale = GetDpiForWindow(win) / 96.f;
    edit = CreateWindowExW(0, L"EDIT", L"", WS_CHILD | WS_VISIBLE | ES_AUTOHSCROLL, 0, 0, 300, 30, win,
                           (HMENU)10, h, NULL);
    if (!edit)
        return 4;
    oldEdit = (WNDPROC)SetWindowLongPtrW(edit, GWLP_WNDPROC, (LONG_PTR)edit_proc);
    SendMessageW(edit, EM_SETLIMITTEXT, 400, 0);
    SendMessageW(edit, 0x1501, TRUE, (LPARAM)L"Type a request…");
    set_font();
    tray.cbSize = sizeof(tray);
    tray.hWnd = win;
    tray.uID = 1;
    tray.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
    tray.uCallbackMessage = WM_TRAY;
    tray.hIcon = c.hIcon;
    COPY(tray.szTip, L"Skyfall  ·  Ctrl+Space");
    Shell_NotifyIconW(NIM_ADD, &tray);
    trayRestart = RegisterWindowMessageW(L"TaskbarCreated");
    registered[0] = RegisterHotKey(win, 1, MOD_CONTROL | MOD_NOREPEAT, VK_SPACE);
    registered[1] = RegisterHotKey(win, 2, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, 'V');
    registered[2] = RegisterHotKey(win, 3, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, VK_ESCAPE);
    SetTimer(win, 1, 100, NULL);
    layout(TRUE);
    ShowWindow(win, SW_SHOWNOACTIVATE);
    if (!registered[0] || !registered[1] || !registered[2]) {
        swprintf(task, LEN(task), L"Unavailable shortcuts%ls%ls%ls",
                 registered[0] ? L"" : L"   Ctrl+Space", registered[1] ? L"" : L"   Ctrl+Alt+V",
                 registered[2] ? L"" : L"   Ctrl+Alt+Esc");
        result(L"Another app may be using a shortcut. Use the bar or the tray menu.");
    }
    MSG msg;
    while (GetMessageW(&msg, NULL, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    CoUninitialize();
    return 0;
}
