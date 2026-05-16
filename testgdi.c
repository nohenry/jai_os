
#include <windows.h>
#include <windowsx.h>
#include <stdio.h>

#include <d2d1.h>
#pragma comment(lib, "d2d1.lib")

D2DApp* g_pApp = nullptr;

// Simple class to handle D2D lifecycle
class D2DApp {
    ID2D1Factory* pFactory = nullptr;
    ID2D1HwndRenderTarget* pRenderTarget = nullptr;
    ID2D1SolidColorBrush* pLightSlateGrayBrush = nullptr;

public:
    D2DApp() {}
    ~D2DApp() {
        if (pFactory) pFactory->Release();
        if (pRenderTarget) pRenderTarget->Release();
        if (pLightSlateGrayBrush) pLightSlateGrayBrush->Release();
    }

    HRESULT Initialize(HWND hwnd) {
        HRESULT hr = D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, &pFactory);
        if (SUCCEEDED(hr)) {
            RECT rc;
            GetClientRect(hwnd, &rc);
            hr = pFactory->CreateHwndRenderTarget(
                D2D1::RenderTargetProperties(),
                D2D1::HwndRenderTargetProperties(hwnd, D2D1::SizeU(rc.right - rc.left, rc.bottom - rc.top)),
                &pRenderTarget);
        }
        if (SUCCEEDED(hr)) {
            hr = pRenderTarget->CreateSolidColorBrush(D2D1::ColorF(D2D1::ColorF::LightSlateGray), &pLightSlateGrayBrush);
        }
        return hr;
    }

    void Render() {
        pRenderTarget->BeginDraw();
        pRenderTarget->Clear(D2D1::ColorF(D2D1::ColorF::White));
        pRenderTarget->DrawRectangle(D2D1::RectF(100.f, 100.f, 300.f, 300.f), pLightSlateGrayBrush);
        pRenderTarget->EndDraw();
    }
};


LRESULT CALLBACK WindowProcD2D(HWND hwnd, UINT uMsg, WPARAM wParam, LPARAM lParam) {
	switch (uMsg) {
	case WM_CLOSE:
		DestroyWindow(hwnd);
		return 0; // Return 0 if you handle the message
	case WM_DESTROY:
		PostQuitMessage(0); // Sends WM_QUIT to exit message loop
		return 0;
	case WM_PAINT:
        if (g_pApp) g_pApp->Render();
        ValidateRect(hwnd, NULL);
		return 0;
	default:
		return DefWindowProc(hwnd, message, wParam, lParam);
	}
}

int box_locked = 0;
int mouse_offset_x, mouse_offset_y;
int box_x = 200, box_y = 200;
RECT old_rect;

HBRUSH bg_brush, rect_brush;

LRESULT CALLBACK WindowProc(HWND hwnd, UINT uMsg, WPARAM wParam, LPARAM lParam) {
	int xpos, ypos;
	RECT rc;
	switch (uMsg) {
	case WM_CLOSE:
		DestroyWindow(hwnd);
		return 0; // Return 0 if you handle the message
	case WM_DESTROY:
		PostQuitMessage(0); // Sends WM_QUIT to exit message loop
		return 0;
	case WM_LBUTTONDOWN: {
		xpos = GET_X_LPARAM(lParam);
		ypos = GET_Y_LPARAM(lParam);

		printf("mouse: %d, %d\n", xpos, ypos);
		if ((xpos > box_x) && (xpos < box_x + 250) && (ypos > box_y) && (ypos < box_y + 250)) {
			box_locked = 1;
			mouse_offset_x = box_x - xpos;
			mouse_offset_y = box_y - ypos;
		}
	} return 0;
	case WM_LBUTTONUP: {
		box_locked = 0;
	} return 0;
	case WM_NCMOUSEMOVE:
		xpos = GET_X_LPARAM(lParam);
		ypos = GET_Y_LPARAM(lParam);
		GetClientRect(hwnd, &rc);

		if (xpos < rc.left) xpos = 0;
		else if (xpos > rc.right) xpos = rc.right;
		else xpos -= rc.left;
		if (ypos < rc.top) ypos = 0;
		else if (ypos > rc.bottom) ypos = rc.bottom;
		else ypos -= rc.top;

		goto do_mouse;
	case WM_MOUSEMOVE: {
		xpos = GET_X_LPARAM(lParam);
		ypos = GET_Y_LPARAM(lParam);
		GetClientRect(hwnd, &rc);
do_mouse:
		
		if (box_locked) {
			old_rect = (RECT) { box_x, box_y, box_x + 250, box_y + 250 };
			box_x = xpos + mouse_offset_x;
			box_y = ypos + mouse_offset_y;
			if (box_x < 0) box_x = 0;
			if (box_y < 0) box_y = 0;

			int width = rc.right - rc.left;
			int height = rc.bottom - rc.top;

			if (box_x + 250 > width) box_x = width - 250;
			if (box_y + 250 > height) box_y = height - 250;

			RECT new_rect = {  box_x, box_y, box_x + 250, box_y + 250  };
			RECT update_rect;
			UnionRect(&update_rect, &new_rect, &old_rect);


			/* RedrawWindow(hwnd, NULL, NULL, RDW_ERASE | RDW_INTERNALPAINT | RDW_INVALIDATE); */
			InvalidateRect(hwnd, &update_rect, TRUE);
			UpdateWindow(hwnd);
		}
	} return 0;
	/* case WM_ERASEBKGND: { */
	/* 	RECT rc; */
	/* 	GetClientRect(hwnd, &rc); */
	/* 	FillRect((HDC)(wParam), &rc, bg_brush); */
	/* } return 1; */
	case WM_ERASEBKGND: return 0;
	case WM_PAINT:
		PAINTSTRUCT ps;
		// BeginPaint prepares the window for painting and retrieves a device context (DC) handle
		HDC hdc = BeginPaint(hwnd, &ps);

		GetClientRect(hwnd, &rc);
		/* int win_width = rc.right - rc.left; */
		/* int win_height = rc.bottom - rc.top; */

		/* int update_width = ps.rcPaint.right - ps.rcPaint.left; */
		/* int update_height = ps.rcPaint.bottom - ps.rcPaint.top; */

		/* int xoffset = ps.rcPaint.left - rc.left; */
		/* int yoffset = ps.rcPaint.top - rc.top; */

		/* HDC renderer_hdcMem = {0}; */
		/* HBITMAP renderer_hbmMem = {0}; */
		/* HANDLE renderer_hOld = {0}; */
		/* renderer_hdcMem = CreateCompatibleDC(hdc); */
		/* renderer_hbmMem = CreateCompatibleBitmap(hdc, update_width, update_height); */

		/* renderer_hOld = SelectObject(renderer_hdcMem, renderer_hbmMem); */

		/* RECT full_rect = { 0, 0, update_width, update_height }; */
		/* FillRect(renderer_hdcMem, &full_rect, bg_brush); */

		/* // Define the coordinates for the rectangle (left, top, right, bottom) */
		/* RECT rectangle = {box_x - xoffset, box_y - yoffset, box_x - xoffset + 250, box_y - yoffset + 250}; */
		/* FillRect(renderer_hdcMem, &rectangle, rect_brush); */


		/* BitBlt(hdc, xoffset, yoffset, update_width, update_height, renderer_hdcMem, 0, 0, SRCCOPY); */
		/* SelectObject(renderer_hdcMem, renderer_hOld); */
		/* DeleteObject(renderer_hbmMem); */
		/* DeleteDC(renderer_hdcMem); */

		/* RECT full_rect = { 0, 0, update_width, update_height }; */
		FillRect(hdc, &ps.rcPaint, bg_brush);

		// Define the coordinates for the rectangle (left, top, right, bottom)
		RECT rectangle = {box_x, box_y, box_x + 250, box_y + 250};
		FillRect(hdc, &rectangle, rect_brush);

		// EndPaint releases the DC and validates the client area
		EndPaint(hwnd, &ps);
		return 0;
	default: return DefWindowProc(hwnd, uMsg, wParam, lParam);
	}
}

int main() {
	const wchar_t CLASS_NAME[]  = L"Sample Window Class";

	WNDCLASS wc = { 0 };

	HINSTANCE hInstance = GetModuleHandleA(NULL);

	wc.lpfnWndProc   = WindowProcD2D;
	wc.hInstance     = hInstance;
	wc.lpszClassName = CLASS_NAME;
	/* wc.hbrBackground = GetStockObject(GRAY_BRUSH); */
	wc.hCursor = LoadCursor(NULL, IDC_ARROW);

	RegisterClass(&wc);

	HWND hwnd = CreateWindowEx(
		0,                              // Optional window styles.
		CLASS_NAME,                     // Window class
		L"Testgdi",    // Window text
		WS_OVERLAPPEDWINDOW,            // Window style
		CW_USEDEFAULT, CW_USEDEFAULT, CW_USEDEFAULT, CW_USEDEFAULT,
		NULL,       // Parent window    
		NULL,       // Menu
		hInstance,  // Instance handle
		NULL        // Additional application data
    );
	SetProcessDPIAware();

	rect_brush = CreateSolidBrush(RGB(125, 0, 0));
	/* bg_brush = CreateSolidBrush(RGB(255, 255, 255)); */
	bg_brush = GetStockObject(GRAY_BRUSH);

	if (hwnd == NULL) {
		return 0;
	}

	ShowWindow(hwnd, SW_SHOW);

	MSG msg = { };
	while (GetMessage(&msg, NULL, 0, 0)) {
		TranslateMessage(&msg);
		DispatchMessage(&msg);
	}

	return 0;
}
