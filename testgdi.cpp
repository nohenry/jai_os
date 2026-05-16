// Minimal Win32 + Direct2D + DirectComposition + DXGI flip model example
// Draws a draggable rectangle with low latency composition

#include <windows.h>
#include <windowsx.h>
#include <d3d11.h>
#include <dxgi1_3.h>
#include <d2d1_1.h>
#include <dcomp.h>
#include <stdio.h>
#include <malloc.h>

#pragma comment(lib, "d3d11.lib")
#pragma comment(lib, "dxgi.lib")
#pragma comment(lib, "d2d1.lib")
#pragma comment(lib, "dcomp.lib")

HWND g_hwnd;
UINT g_dpi;

#define USE_DIRECTCOMPOSITION 0

ID3D11Device*           g_d3dDevice = nullptr;
IDXGIDevice* dxgiDevice;
ID3D11DeviceContext*    g_d3dContext = nullptr;
IDXGISwapChain1*        g_swapChain = nullptr;
ID2D1Factory1*          g_d2dFactory = nullptr;
ID2D1Device*            g_d2dDevice = nullptr;
ID2D1DeviceContext*     g_d2dContext = nullptr;
ID2D1Bitmap1*           g_d2dTargetBitmap = nullptr;

IDCompositionDevice*    g_dcompDevice = nullptr;
IDCompositionTarget*    g_dcompTarget = nullptr;
IDCompositionVisual*    g_visual = nullptr;
IDCompositionSurface*   g_surface = nullptr;

FLOAT rectX = 100, rectY = 100;
bool dragging = false;
POINT lastMouse = {};

void InitD3D(HWND hwnd)
{
    D3D_FEATURE_LEVEL level;
    D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr,
        D3D11_CREATE_DEVICE_BGRA_SUPPORT,
        nullptr, 0, D3D11_SDK_VERSION,
        &g_d3dDevice, &level, &g_d3dContext);

    g_d3dDevice->QueryInterface(__uuidof(IDXGIDevice), (void**)&dxgiDevice);

    IDXGIAdapter* adapter;
    dxgiDevice->GetAdapter(&adapter);

    IDXGIOutput* output;
    for (UINT index = 0; adapter->EnumOutputs(index, &output) != DXGI_ERROR_NOT_FOUND; index++) {
        break;
    }

    IDXGIFactory2* factory;
    adapter->GetParent(__uuidof(IDXGIFactory2), (void**)&factory);

    RECT rc;
    GetClientRect(hwnd, &rc);

    DXGI_SWAP_CHAIN_DESC1 desc = {};
    desc.Width = rc.right - rc.left;
    desc.Height = rc.bottom - rc.top;
    desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    desc.SampleDesc.Count = 1;
    desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    desc.BufferCount = 2;
    desc.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD; // flip model

    #if USE_DIRECTCOMPOSITION
    factory->CreateSwapChainForComposition(g_d3dDevice, &desc, nullptr, &g_swapChain);
    #else
    factory->CreateSwapChainForHwnd(g_d3dDevice, hwnd, &desc, NULL, output, &g_swapChain);
    #endif

    dxgiDevice->Release();
    adapter->Release();
    factory->Release();
}

void InitD2D()
{
    D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, &g_d2dFactory);

    IDXGIDevice* dxgiDevice;
    g_d3dDevice->QueryInterface(&dxgiDevice);

    g_d2dFactory->CreateDevice(dxgiDevice, &g_d2dDevice);
    g_d2dDevice->CreateDeviceContext(D2D1_DEVICE_CONTEXT_OPTIONS_NONE, &g_d2dContext);

    dxgiDevice->Release();
}

void InitDComp(HWND hwnd)
{
    DCompositionCreateDevice(nullptr, __uuidof(IDCompositionDevice), (void**)&g_dcompDevice);

    g_dcompDevice->CreateTargetForHwnd(hwnd, TRUE, &g_dcompTarget);
    g_dcompDevice->CreateVisual(&g_visual);

    g_visual->SetContent(g_swapChain);
    g_dcompTarget->SetRoot(g_visual);

    g_dcompDevice->Commit();
}

// void InitDComp(HWND hwnd)
// {
//     DCompositionCreateDevice(dxgiDevice, __uuidof(IDCompositionDevice), (void**)&g_dcompDevice);

//     g_dcompDevice->CreateTargetForHwnd(hwnd, TRUE, &g_dcompTarget);
//     g_dcompDevice->CreateVisual(&g_visual);

//     // Create a surface for the rectangle
//     auto result = g_dcompDevice->CreateSurface(100, 100, DXGI_FORMAT_B8G8R8A8_UNORM,
//         DXGI_ALPHA_MODE_IGNORE, &g_surface);
//     // printf("result %x\n", result);

//     g_visual->SetContent(g_surface);
//     g_visual->SetOffsetX(rectX);
//     g_visual->SetOffsetY(rectY);

//     g_dcompTarget->SetRoot(g_visual);
//     g_dcompDevice->Commit();
// }

void DrawRectangleOnce()
{
    POINT offset = {};
    IDXGISurface1* dxgiSurface = nullptr;

    g_surface->BeginDraw(nullptr, __uuidof(IDXGISurface1), (void**)&dxgiSurface, &offset);

    HDC dc;
    dxgiSurface->GetDC(FALSE, &dc);

    RECT r = { offset.x, offset.y, offset.x + 100, offset.y + 100 };
    printf("%d, %d\n", offset.x, offset.y);

    HBRUSH rect_brush = CreateSolidBrush(RGB(125, 0, 0));
    FillRect(dc, &r, rect_brush);
    dxgiSurface->ReleaseDC(NULL);

    // ID2D1Bitmap1* bitmap;

    // D2D1_BITMAP_PROPERTIES1 props =
    //     D2D1::BitmapProperties1(
    //         D2D1_BITMAP_OPTIONS_TARGET,
    //         D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM,
    //             D2D1_ALPHA_MODE_PREMULTIPLIED));

    // g_d2dContext->CreateBitmapFromDxgiSurface(dxgiSurface, &props, &bitmap);
    // g_d2dContext->SetTarget(bitmap);

    // g_d2dContext->BeginDraw();
    // g_d2dContext->Clear(D2D1::ColorF(0, 0));

    // ID2D1SolidColorBrush* brush;
    // g_d2dContext->CreateSolidColorBrush(D2D1::ColorF(D2D1::ColorF::Red), &brush);

    // g_d2dContext->FillRectangle(D2D1::RectF(0, 0, 100, 100), brush);

    // brush->Release();
    // g_d2dContext->EndDraw();

    // bitmap->Release();
    // dxgiSurface->Release();

    g_surface->EndDraw();
}

void CreateRenderTarget()
{
    IDXGISurface* surface;
    g_swapChain->GetBuffer(0, __uuidof(IDXGISurface), (void**)&surface);

 D2D1_BITMAP_PROPERTIES1 props =
        D2D1::BitmapProperties1(
            D2D1_BITMAP_OPTIONS_TARGET | D2D1_BITMAP_OPTIONS_CANNOT_DRAW,
            D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED));

    g_d2dContext->CreateBitmapFromDxgiSurface(surface, &props, &g_d2dTargetBitmap);
    g_d2dContext->SetTarget(g_d2dTargetBitmap);

    surface->Release();
}

void Render()
{
    g_d2dContext->BeginDraw();
    g_d2dContext->Clear(D2D1::ColorF(D2D1::ColorF::Black));

    ID2D1SolidColorBrush* brush;
    g_d2dContext->CreateSolidColorBrush(D2D1::ColorF(D2D1::ColorF::Red), &brush);

    D2D1_RECT_F rect = D2D1::RectF(rectX, rectY, rectX + 100, rectY + 100);
    g_d2dContext->FillRectangle(rect, brush);

    brush->Release();
    g_d2dContext->EndDraw();

    g_swapChain->Present(0, 0);

    #if USE_DIRECTCOMPOSITION
    g_dcompDevice->Commit();
    #endif
}

#include <dwmapi.h>

// void Render() {
//     g_visual->SetOffsetX(rectX);
//     g_visual->SetOffsetY(rectY);
//     g_dcompDevice->Commit();
// }

LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam)
{
    switch (msg)
    {
    case WM_LBUTTONDOWN:
        dragging = true;
        lastMouse.x = rectX - GET_X_LPARAM(lParam);
        lastMouse.y = rectY - GET_Y_LPARAM(lParam);
        SetCapture(hwnd);
        return 0;

    case WM_LBUTTONUP:
        dragging = false;
        ReleaseCapture();
        return 0;

    case WM_MOUSEMOVE:
        if (dragging)
        {
            RECT rc;
            GetClientRect(hwnd, &rc);
            POINT p = { GET_X_LPARAM(lParam), GET_Y_LPARAM(lParam) };
            rectX = (p.x + lastMouse.x);
            rectY = (p.y + lastMouse.y);

            if (rectX < 0)  rectX = 0;
            if (rectY < 0)  rectY = 0;
            if (rectX  + 100> rc.right - rc.left) rectX = rc.right - rc.left - 100;
            if (rectY  + 100> rc.bottom - rc.top) rectY = rc.bottom - rc.top - 100;
            Render(); // immediate redraw for low latency
        }
        return 0;
    case WM_PAINT:
        Render();
        ValidateRect(hwnd, nullptr);
        return 0;

    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProc(hwnd, msg, wParam, lParam);
}

int main()
{
    HINSTANCE hInstance = GetModuleHandle(NULL);
    WNDCLASS wc = {};
    wc.lpfnWndProc = WndProc;
    wc.hInstance = hInstance;
    wc.lpszClassName = L"DCompSample";
    wc.hCursor = LoadCursor(NULL, IDC_ARROW);
    // wc.hbrBackground = (HBRUSH)(COLOR_WINDOW+2);
    wc.hbrBackground = NULL;
    RegisterClass(&wc);

    g_hwnd = CreateWindow(wc.lpszClassName, L"D2D + DComp Drag",
        WS_OVERLAPPEDWINDOW | WS_VISIBLE,
        100, 100, 800, 600,
        nullptr, nullptr, hInstance, nullptr);
    SetProcessDPIAware();

    InitD3D(g_hwnd);
    InitD2D();
    #if USE_DIRECTCOMPOSITION
    InitDComp(g_hwnd);
    #endif
    // DrawRectangleOnce();
    CreateRenderTarget();

    RAWINPUTDEVICE rid = {};
    rid.usUsagePage = 0x01; // HID_USAGE_PAGE_GENERIC
    rid.usUsage = 0x02;     // HID_USAGE_GENERIC_MOUSE
    rid.dwFlags = 0;        // or RIDEV_INPUTSINK for background input
    rid.hwndTarget = g_hwnd;

    RegisterRawInputDevices(&rid, 1, sizeof(rid));
    g_dpi = GetDpiForWindow(g_hwnd);
    printf("DPI: %u\n", g_dpi);


    bool run = true;
    while (run) {

        MSG msg;
        while (PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE)) {
            TranslateMessage(&msg);
            DispatchMessage(&msg);
        }
        Render();
    }

    return 0;
}
