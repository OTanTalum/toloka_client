#include "mini_window.h"

#include <dwmapi.h>

#include <algorithm>

namespace {

constexpr int kWidth = 480;
constexpr int kMinWidth = 240;
constexpr int kMargin = 24;

// У старіших Windows SDK цих назв немає, а Windows 10 на них не зважає.
constexpr DWORD kBorderColorAttribute = 34;     // DWMWA_BORDER_COLOR
constexpr COLORREF kBorderDefault = 0xFFFFFFFF;  // DWMWA_COLOR_DEFAULT
constexpr COLORREF kBorderNone = 0xFFFFFFFE;     // DWMWA_COLOR_NONE

int Scale(HWND window, int size) {
  return ::MulDiv(size, ::GetDpiForWindow(window), 96);
}

void SetBorder(HWND window, COLORREF color) {
  ::DwmSetWindowAttribute(window, kBorderColorAttribute, &color,
                          sizeof(color));
}

}  // namespace

RECT MiniWindow::Placement(HWND window) const {
  const bool remembered = !::IsRectEmpty(&last_);
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  ::GetMonitorInfo(
      remembered ? ::MonitorFromRect(&last_, MONITOR_DEFAULTTONEAREST)
                 : ::MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST),
      &monitor);
  const RECT& work = monitor.rcWork;
  const int margin = Scale(window, kMargin);

  int width = remembered ? last_.right - last_.left : Scale(window, kWidth);
  width = std::min(width, static_cast<int>(work.right - work.left));
  int height = static_cast<int>(width / aspect_);
  if (height > work.bottom - work.top) {
    height = work.bottom - work.top;
    width = static_cast<int>(height * aspect_);
  }
  // Наступне відео може мати інші пропорції, тому тримаємо правий нижній кут.
  int left = (remembered ? last_.right : work.right - margin) - width;
  int top = (remembered ? last_.bottom : work.bottom - margin) - height;
  // Монітор могли від'єднати.
  left = std::clamp(left, static_cast<int>(work.left),
                    static_cast<int>(work.right) - width);
  top = std::clamp(top, static_cast<int>(work.top),
                   static_cast<int>(work.bottom) - height);
  return {left, top, left + width, top + height};
}

void MiniWindow::Open(HWND window, double aspect) {
  if (window_ || !window) return;
  aspect_ = std::clamp(aspect, 0.5, 3.0);
  style_ = ::GetWindowLongPtr(window, GWL_STYLE);
  placement_.length = sizeof(placement_);
  ::GetWindowPlacement(window, &placement_);
  const RECT rect = Placement(window);
  window_ = window;

  // Без WS_THICKFRAME система не дала б змінювати розмір, а саму рамку
  // прибирає WM_NCCALCSIZE.
  ::SetWindowLongPtr(
      window, GWL_STYLE,
      (style_ & ~(WS_CAPTION | WS_MAXIMIZEBOX)) | WS_POPUP | WS_THICKFRAME);
  if (::IsZoomed(window)) {
    WINDOWPLACEMENT normal = placement_;
    normal.showCmd = SW_SHOWNORMAL;
    normal.rcNormalPosition = rect;
    ::SetWindowPlacement(window, &normal);
  }
  SetBorder(window, kBorderNone);
  ::SetWindowPos(window, HWND_TOPMOST, rect.left, rect.top,
                 rect.right - rect.left, rect.bottom - rect.top,
                 SWP_FRAMECHANGED);
}

void MiniWindow::Close() {
  if (!window_) return;
  HWND window = window_;
  // Згорнуте вікно стоїть поза екраном.
  if (!::IsIconic(window)) ::GetWindowRect(window, &last_);
  window_ = nullptr;

  SetBorder(window, kBorderDefault);
  // Розгорнутим вікно зробить SetWindowPlacement.
  ::SetWindowLongPtr(window, GWL_STYLE,
                     (style_ & ~WS_MAXIMIZE) | WS_VISIBLE);
  ::SetWindowPlacement(window, &placement_);
  ::SetWindowPos(window, HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED);
}

void MiniWindow::Drag(WPARAM hit) {
  // Кнопку вже могли відпустити, і вікно прилипло б до миші.
  if (!window_ || ::GetKeyState(VK_LBUTTON) >= 0) return;
  POINT cursor;
  ::GetCursorPos(&cursor);
  ::ReleaseCapture();
  ::PostMessage(window_, WM_NCLBUTTONDOWN, hit,
                MAKELPARAM(cursor.x, cursor.y));
}

std::optional<LRESULT> MiniWindow::HandleMessage(HWND window, UINT message,
                                                 WPARAM wparam,
                                                 LPARAM lparam) {
  if (!window_) return std::nullopt;
  switch (message) {
    case WM_NCCALCSIZE:
      // Вміст займає все вікно разом із місцем рамки.
      if (wparam) return 0;
      break;

    case WM_GETMINMAXINFO: {
      const int width = Scale(window, kMinWidth);
      reinterpret_cast<MINMAXINFO*>(lparam)->ptMinTrackSize = {
          width, static_cast<LONG>(width / aspect_)};
      return 0;
    }

    case WM_SIZING: {
      auto rect = reinterpret_cast<RECT*>(lparam);
      if (wparam == WMSZ_TOP || wparam == WMSZ_BOTTOM) {
        rect->right = rect->left + static_cast<LONG>(
                                       (rect->bottom - rect->top) * aspect_);
        return TRUE;
      }
      const LONG height =
          static_cast<LONG>((rect->right - rect->left) / aspect_);
      if (wparam == WMSZ_TOPLEFT || wparam == WMSZ_TOPRIGHT) {
        rect->top = rect->bottom - height;
      } else {
        rect->bottom = rect->top + height;
      }
      return TRUE;
    }

    case WM_EXITSIZEMOVE: {
      // Відпускання кнопки забрала система, а без нього Flutter вважав би її
      // натиснутою й пропустив наступний клік.
      HWND view = ::GetWindow(window, GW_CHILD);
      POINT cursor;
      ::GetCursorPos(&cursor);
      ::ScreenToClient(view, &cursor);
      ::PostMessage(view, WM_LBUTTONUP, 0, MAKELPARAM(cursor.x, cursor.y));
      break;
    }
  }
  return std::nullopt;
}
