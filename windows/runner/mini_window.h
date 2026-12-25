#ifndef RUNNER_MINI_WINDOW_H_
#define RUNNER_MINI_WINDOW_H_

#include <windows.h>

#include <optional>

// Перетворює головне вікно на маленьке без рамок поверх усіх вікон і назад.
class MiniWindow {
 public:
  // |aspect| — ширина відео, поділена на висоту.
  void Open(HWND window, double aspect);
  void Close();

  // Далі вікно веде система, доки не відпустять ліву кнопку миші. |hit| —
  // HTCAPTION для переміщення або край, наприклад HTBOTTOMRIGHT.
  void Drag(WPARAM hit);

  std::optional<LRESULT> HandleMessage(HWND window, UINT message,
                                       WPARAM wparam, LPARAM lparam);

 private:
  RECT Placement(HWND window) const;

  // nullptr, доки вікно звичайне.
  HWND window_ = nullptr;
  double aspect_ = 16.0 / 9;
  LONG_PTR style_ = 0;
  WINDOWPLACEMENT placement_{};

  // Де маленьке вікно було минулого разу; порожній — ще не відкривали.
  RECT last_{};
};

#endif  // RUNNER_MINI_WINDOW_H_
