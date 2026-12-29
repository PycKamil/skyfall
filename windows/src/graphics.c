#include "sky.h"
#include <d3d11.h>
/* The Microsoft SDK exposes DirectWrite via C++ headers. Declare the small
   subset of the stable COM ABI used here so every translation unit stays C. */
typedef struct {
    float r, g, b, a;
} Color;
typedef struct {
    float l, t, r, b;
} Bounds;
typedef struct {
    Bounds rect;
    float rx, ry;
} Rounded;
typedef struct {
    int type, fmt, alpha;
    float dpiX, dpiY;
    int usage, level;
} Props;
typedef struct {
    void *unused[15];
    HRESULT(WINAPI *surface)(void *, IDXGISurface *, const Props *, void **);
} FactoryTable;
typedef struct {
    void *unused[15];
    HRESULT(WINAPI *format)(void *, LPCWSTR, void *, int, int, int, float, LPCWSTR, void **);
} WriteTable;
typedef struct {
    void *unused[3];
    HRESULT(WINAPI *align)(void *, int);
    HRESULT(WINAPI *paragraph)(void *, int);
    HRESULT(WINAPI *wrap)(void *, int);
} FormatTable;
typedef struct {
    void *unused[8];
    void(WINAPI *color)(void *, const Color *);
} BrushTable;
typedef struct {
    void *unused[8];
    HRESULT(WINAPI *brush)(void *, const Color *, void *, void **);
    void *to19[10];
    void(WINAPI *roundFill)(void *, const Rounded *, void *);
    void *to27[7];
    void(WINAPI *text)(void *, LPCWSTR, UINT, void *, const Bounds *, void *, UINT, int);
    void *to47[19];
    void(WINAPI *clear)(void *, const Color *);
    void(WINAPI *begin)(void *);
    HRESULT(WINAPI *end)(void *, UINT64 *, UINT64 *);
} TargetTable;
#define VT(t, p) (*(const t *const *)(p))
HRESULT WINAPI D2D1CreateFactory(int, REFIID, const void *, void **);
HRESULT WINAPI DWriteCreateFactory(int, REFIID, IUnknown **);
static const GUID d2id = {0x06152247, 0x6f50, 0x465a, {0x92, 0x45, 0x11, 0x8b, 0xfd, 0x3b, 0x60, 0x07}};
static const GUID dwid = {0xb859ee5a, 0xd838, 0x4b5b, {0xa2, 0xe8, 0x1a, 0xdc, 0x7d, 0x93, 0xdb, 0x48}};
static const GUID sid = {0xcafcb56c, 0x6ac3, 0x4889, {0xbf, 0x47, 0x9e, 0x23, 0xbb, 0xd2, 0x60, 0xec}};
static void *factory, *writeFactory, *rt, *brush, *fonts[32][16];
static IDXGISwapChain *chain;
static ID3D11Device *device;
static int width, height;
static float dpi;
static void release_surface(void) {
    DROP(brush);
    DROP(rt);
}
void close_graphics(void) {
    release_surface();
    DROP(chain);
    DROP(device);
    DROP(factory);
    DROP(writeFactory);
    for (int i = 0; i < 32; i++)
        for (int j = 0; j < 16; j++)
            DROP(fonts[i][j]);
}
static BOOL setup(HWND w, int cx, int cy, float scale) {
    if (!factory && FAILED(D2D1CreateFactory(0, &d2id, NULL, &factory)))
        return FALSE;
    if (!writeFactory && FAILED(DWriteCreateFactory(0, &dwid, (IUnknown **)&writeFactory)))
        return FALSE;
    if (!chain) {
        DXGI_SWAP_CHAIN_DESC d = {0};
        d.OutputWindow = w;
        d.Windowed = TRUE;
        d.BufferCount = 1;
        d.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
        d.BufferDesc.Width = cx;
        d.BufferDesc.Height = cy;
        d.BufferDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
        d.SampleDesc.Count = 1;
        for (int i = 0; i < 2 && !chain; i++) {
            D3D11CreateDeviceAndSwapChain(NULL, i ? D3D_DRIVER_TYPE_WARP : D3D_DRIVER_TYPE_HARDWARE,
                                          NULL, D3D11_CREATE_DEVICE_BGRA_SUPPORT, NULL, 0,
                                          D3D11_SDK_VERSION, &d, &chain, &device, NULL, NULL);
        }
        if (!chain)
            return FALSE;
    } else if (cx != width || cy != height || scale != dpi) {
        release_surface();
        if (FAILED(IDXGISwapChain_ResizeBuffers(chain, 0, cx, cy, DXGI_FORMAT_UNKNOWN, 0)))
            return FALSE;
    }
    width = cx;
    height = cy;
    dpi = scale;
    if (!rt) {
        IDXGISurface *surface = NULL;
        if (FAILED(IDXGISwapChain_GetBuffer(chain, 0, &sid, (void **)&surface)))
            return FALSE;
        Props p = {0, DXGI_FORMAT_B8G8R8A8_UNORM, 3, 96 * scale, 96 * scale, 0, 0};
        HRESULT hr = VT(FactoryTable, factory)->surface(factory, surface, &p, &rt);
        DROP(surface);
        if (FAILED(hr))
            return FALSE;
        Color c = {0, 0, 0, 1};
        if (FAILED(VT(TargetTable, rt)->brush(rt, &c, NULL, &brush)))
            return FALSE;
    }
    return TRUE;
}
BOOL begin_frame(HWND w, float scale) {
    RECT r;
    GetClientRect(w, &r);
    if (!setup(w, r.right, r.bottom, scale)) {
        close_graphics();
        return FALSE;
    }
    VT(TargetTable, rt)->begin(rt);
    Color bg = {0.96f, 0.97f, 0.98f, 1};
    VT(TargetTable, rt)->clear(rt, &bg);
    return TRUE;
}
void end_frame(void) {
    if (FAILED(VT(TargetTable, rt)->end(rt, NULL, NULL)) || FAILED(IDXGISwapChain_Present(chain, 1, 0)))
        close_graphics();
}
static void tint(unsigned rgb) {
    Color c = {(rgb >> 16) / 255.f, ((rgb >> 8) & 255) / 255.f, (rgb & 255) / 255.f, 1};
    VT(BrushTable, brush)->color(brush, &c);
}
static Bounds bounds(Box b) { return (Bounds){b.x, b.y, b.x + b.w, b.y + b.h}; }
void fill(Box b, float rad, unsigned color) {
    Rounded r = {bounds(b), rad, rad};
    tint(color);
    VT(TargetTable, rt)->roundFill(rt, &r, brush);
}
void label(Box b, const wchar_t *s, float size, unsigned color, int flags) {
    if (!s || !*s || size >= 32)
        return;
    void **f = &fonts[(int)size][flags];
    if (!*f) {
        if (FAILED(VT(WriteTable, writeFactory)
                       ->format(writeFactory, (flags & ICON) ? L"Segoe MDL2 Assets" : L"Segoe UI", NULL,
                                (flags & BOLD) ? 600 : 400, 0, 5, size, L"en-us", f)))
            return;
        VT(FormatTable, *f)->align(*f, (flags & CENTER) ? 2 : 0);
        VT(FormatTable, *f)->paragraph(*f, (flags & WRAP) ? 0 : 2);
        VT(FormatTable, *f)->wrap(*f, (flags & WRAP) ? 0 : 1);
    }
    Bounds r = bounds(b);
    tint(color);
    VT(TargetTable, rt)->text(rt, s, (UINT)wcslen(s), *f, &r, brush, 2, 0);
}
/* This diagnostic runs only on explicit --self-test. It never reads the desktop. */
BOOL graphics_test(HWND w) {
    if (!begin_frame(w, 1.0f))
        return FALSE;
    fill((Box){0, 0, 320, 64}, 0, 0x1265df);
    label((Box){0, 0, 320, 64}, L"Skyfall", 22, 0xffffff, CENTER | BOLD);
    if (FAILED(VT(TargetTable, rt)->end(rt, NULL, NULL)))
        return FALSE;
    static const GUID tid = {
        0x6f15aaf2, 0xd208, 0x4e89, {0x9a, 0xb4, 0x48, 0x95, 0x35, 0xd3, 0x4f, 0x9c}};
    ID3D11DeviceContext *ctx = NULL;
    ID3D11Texture2D *back = NULL, *copy = NULL;
    D3D11_TEXTURE2D_DESC desc = {0};
    D3D11_MAPPED_SUBRESOURCE map = {0};
    BOOL passed = FALSE;
    ID3D11Device_GetImmediateContext(device, &ctx);
    if (!ctx || FAILED(IDXGISwapChain_GetBuffer(chain, 0, &tid, (void **)&back)))
        goto done;
    ID3D11Texture2D_GetDesc(back, &desc);
    if (desc.Width < 320 || desc.Height < 64)
        goto done;
    desc.Usage = D3D11_USAGE_STAGING;
    desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    desc.BindFlags = 0;
    desc.MiscFlags = 0;
    if (FAILED(ID3D11Device_CreateTexture2D(device, &desc, NULL, &copy)))
        goto done;
    ID3D11DeviceContext_CopyResource(ctx, (ID3D11Resource *)copy, (ID3D11Resource *)back);
    if (FAILED(ID3D11DeviceContext_Map(ctx, (ID3D11Resource *)copy, 0, D3D11_MAP_READ, 0, &map)))
        goto done;
    int blue = 0, white = 0;
    for (unsigned y = 1; y < 63; y++)
        for (unsigned x = 1; x < 319; x++) {
            BYTE *p = (BYTE *)map.pData + y * map.RowPitch + x * 4;
            if (p[0] > 200 && p[1] >= 80 && p[1] <= 125 && p[2] < 40)
                blue++;
            if (p[0] > 230 && p[1] > 210 && p[2] > 200)
                white++;
        }
    passed = blue > 15000 && white > 30;
    ID3D11DeviceContext_Unmap(ctx, (ID3D11Resource *)copy, 0);
done:
    DROP(back);
    DROP(copy);
    DROP(ctx);
    return passed;
}
