
#include "sky.h"
#include <wincrypt.h>
#include <initguid.h>
#include <wincodec.h>

/* Capture only the chosen HWND.
   Never fall back to grabbing the desktop. */

char *capture(HWND w)
{
    RECT r;

    HDC src = NULL;
    HDC dst = NULL;
    HDC screen = NULL;

    HBITMAP bmp_full = NULL;
    HBITMAP bmp_small = NULL;

    HGDIOBJ old_src = NULL;
    HGDIOBJ old_dst = NULL;

    IWICImagingFactory *f = NULL;
    IWICBitmapEncoder *enc = NULL;
    IWICBitmapFrameEncode *frame = NULL;
    IStream *stream = NULL;

    WICPixelFormatGUID fmt = GUID_WICPixelFormat24bppBGR;

    BITMAPINFO b = {0};
    STATSTG st = {0};

    HGLOBAL mem = NULL;

    BYTE *pixels = NULL;
    BYTE *data = NULL;

    char *result = NULL;

    DWORD len = 0;
    DWORD flags = CRYPT_STRING_BASE64 |
                  CRYPT_STRING_NOCRLF;

    int x, y;
    int longest;
    int width, height;

    UINT stride;

    if (!w || !IsWindow(w))
        return NULL;

    if (!GetWindowRect(w, &r) || IsIconic(w))
        return NULL;

    x = r.right - r.left;
    y = r.bottom - r.top;

    if (x <= 0 || y <= 0 ||
        x > 8192 || y > 8192 ||
        (long long)x * y > 24000000)
    {
        return NULL;
    }

    screen = GetDC(NULL);

    if (!screen)
        goto cleanup;

    src = CreateCompatibleDC(screen);
    dst = CreateCompatibleDC(screen);

    if (!src || !dst)
        goto cleanup;

    bmp_full = CreateCompatibleBitmap(screen, x, y);

    ReleaseDC(NULL, screen);
    screen = NULL;

    if (!bmp_full)
        goto cleanup;

    longest = max(x, y);

    width = longest > 1280
        ? max(1, MulDiv(x, 1280, longest))
        : x;

    height = longest > 1280
        ? max(1, MulDiv(y, 1280, longest))
        : y;

    b.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    b.bmiHeader.biWidth = width;
    b.bmiHeader.biHeight = -height;
    b.bmiHeader.biPlanes = 1;
    b.bmiHeader.biBitCount = 24;
    b.bmiHeader.biCompression = BI_RGB;

    bmp_small = CreateDIBSection(
        dst,
        &b,
        DIB_RGB_COLORS,
        (void **)&pixels,
        NULL,
        0
    );

    if (!bmp_small || !pixels)
        goto cleanup;

    stride = ((UINT)width * 3u + 3u) & ~3u;

    old_src = SelectObject(src, bmp_full);
    old_dst = SelectObject(dst, bmp_small);

    if (!old_src || old_src == HGDI_ERROR ||
        !old_dst || old_dst == HGDI_ERROR)
    {
        goto cleanup;
    }

    PatBlt(src, 0, 0, x, y, BLACKNESS);

    if (!PrintWindow(w, src, 2))
        goto cleanup;

    SetStretchBltMode(dst, HALFTONE);
    SetBrushOrgEx(dst, 0, 0, NULL);

    if (!StretchBlt(
        dst,
        0, 0,
        width, height,
        src,
        0, 0,
        x, y,
        SRCCOPY))
    {
        goto cleanup;
    }

    GdiFlush();

    if (FAILED(CoCreateInstance(
        &CLSID_WICImagingFactory,
        NULL,
        CLSCTX_INPROC_SERVER,
        &IID_IWICImagingFactory,
        (void **)&f)))
    {
        goto cleanup;
    }

    if (FAILED(CreateStreamOnHGlobal(
        NULL, TRUE, &stream)))
    {
        goto cleanup;
    }

    if (FAILED(IWICImagingFactory_CreateEncoder(
        f,
        &GUID_ContainerFormatJpeg,
        NULL,
        &enc)))
    {
        goto cleanup;
    }

    if (FAILED(IWICBitmapEncoder_Initialize(
        enc,
        stream,
        WICBitmapEncoderNoCache)))
    {
        goto cleanup;
    }

    if (FAILED(IWICBitmapEncoder_CreateNewFrame(
        enc, &frame, NULL)))
    {
        goto cleanup;
    }

    if (FAILED(IWICBitmapFrameEncode_Initialize(
        frame, NULL)))
    {
        goto cleanup;
    }

    if (FAILED(IWICBitmapFrameEncode_SetSize(
        frame, (UINT)width, (UINT)height)))
    {
        goto cleanup;
    }

    if (FAILED(IWICBitmapFrameEncode_SetPixelFormat(
        frame, &fmt)))
    {
        goto cleanup;
    }

    if (!IsEqualGUID(
        &fmt,
        &GUID_WICPixelFormat24bppBGR))
    {
        goto cleanup;
    }

    if (FAILED(IWICBitmapFrameEncode_WritePixels(
        frame,
        (UINT)height,
        stride,
        stride * (UINT)height,
        pixels)))
    {
        goto cleanup;
    }

    if (FAILED(IWICBitmapFrameEncode_Commit(frame)))
        goto cleanup;

    if (FAILED(IWICBitmapEncoder_Commit(enc)))
        goto cleanup;

    if (FAILED(IStream_Stat(
        stream, &st, STATFLAG_NONAME)))
    {
        goto cleanup;
    }

    if (st.cbSize.HighPart != 0 ||
        st.cbSize.LowPart == 0)
    {
        goto cleanup;
    }

    if (FAILED(GetHGlobalFromStream(stream, &mem)))
        goto cleanup;

    data = (BYTE *)GlobalLock(mem);

    if (!data)
        goto cleanup;

    if (!CryptBinaryToStringA(
        data,
        st.cbSize.LowPart,
        flags,
        NULL,
        &len))
    {
        goto cleanup;
    }

    result = (char *)malloc(len);

    if (!result)
        goto cleanup;

    if (!CryptBinaryToStringA(
        data,
        st.cbSize.LowPart,
        flags,
        result,
        &len))
    {
        free(result);
        result = NULL;
    }

cleanup:

    if (data && mem)
        GlobalUnlock(mem);

    DROP(frame);
    DROP(enc);
    DROP(stream);
    DROP(f);

    if (src && old_src && old_src != HGDI_ERROR)
        SelectObject(src, old_src);

    if (dst && old_dst && old_dst != HGDI_ERROR)
        SelectObject(dst, old_dst);

    if (bmp_full)
        DeleteObject(bmp_full);

    if (bmp_small)
        DeleteObject(bmp_small);

    if (src)
        DeleteDC(src);

    if (dst)
        DeleteDC(dst);

    if (screen)
        ReleaseDC(NULL, screen);

    return result;
}
