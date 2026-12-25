#ifndef RUNNER_MINI_WINDOW_H_
#define RUNNER_MINI_WINDOW_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// Зменшує головне вікно до самого відео: без рамок, поверх усіх вікон.
// Те саме для Windows робить windows/runner/mini_window.cpp.
class MiniWindow {
 public:
  MiniWindow(GtkWindow* window, FlView* view) : window_(window), view_(view) {}
  ~MiniWindow();

  void Open(double aspect);

  // Повертає вікну попередні місце й розмір.
  void Close();

  // hit — частина рамки з WindowHit у lib/ui/mini_window.dart.
  void Drag(int64_t hit);

 private:
  void Shrink();
  GdkRectangle Placement() const;
  void ReleaseButton(GdkDevice* pointer);

  GtkWindow* window_;
  FlView* view_;
  bool open_ = false;
  // Таймер, доки вікно виходить із повного екрана.
  guint waiting_ = 0;
  int attempts_ = 0;
  bool maximized_ = false;
  double aspect_ = 16.0 / 9;
  GdkRectangle normal_ = {};
  // Де маленьке вікно стояло востаннє.
  GdkRectangle last_ = {};
};

#endif  // RUNNER_MINI_WINDOW_H_
