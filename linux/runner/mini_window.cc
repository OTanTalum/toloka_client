#include "mini_window.h"

#include <algorithm>

namespace {

constexpr int kWidth = 480;
constexpr int kMinWidth = 240;
constexpr int kMargin = 24;

GdkRectangle Geometry(GtkWindow* window) {
  GdkRectangle rect;
  gtk_window_get_position(window, &rect.x, &rect.y);
  gtk_window_get_size(window, &rect.width, &rect.height);
  return rect;
}

GdkWindowState State(GtkWindow* window) {
  return gdk_window_get_state(gtk_widget_get_window(GTK_WIDGET(window)));
}

}  // namespace

GdkRectangle MiniWindow::Placement() const {
  const bool remembered = last_.width > 0;
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window_));
  GdkMonitor* monitor =
      remembered
          ? gdk_display_get_monitor_at_point(display,
                                             last_.x + last_.width / 2,
                                             last_.y + last_.height / 2)
          : gdk_display_get_monitor_at_window(
                display, gtk_widget_get_window(GTK_WIDGET(window_)));
  GdkRectangle work;
  gdk_monitor_get_workarea(monitor, &work);

  int width = std::min(remembered ? last_.width : kWidth, work.width);
  int height = static_cast<int>(width / aspect_);
  if (height > work.height) {
    height = work.height;
    width = static_cast<int>(height * aspect_);
  }
  // Наступне відео може мати інші пропорції, тому тримаємо правий нижній кут.
  const int right =
      remembered ? last_.x + last_.width : work.x + work.width - kMargin;
  const int bottom =
      remembered ? last_.y + last_.height : work.y + work.height - kMargin;
  // Монітор могли від'єднати.
  return {std::clamp(right - width, work.x, work.x + work.width - width),
          std::clamp(bottom - height, work.y, work.y + work.height - height),
          width, height};
}

MiniWindow::~MiniWindow() {
  if (waiting_) g_source_remove(waiting_);
}

void MiniWindow::Open(double aspect) {
  if (open_ || waiting_) return;
  aspect_ = std::clamp(aspect, 0.5, 3.0);
  if (!(State(window_) & GDK_WINDOW_STATE_FULLSCREEN)) {
    Shrink();
    return;
  }
  // Плеєр щойно попросив систему вийти з повного екрана. Доки вона цього не
  // зробила, справжні місце й розмір вікна невідомі.
  attempts_ = 0;
  waiting_ = g_timeout_add(
      50,
      [](gpointer data) -> gboolean {
        auto self = static_cast<MiniWindow*>(data);
        if (State(self->window_) & GDK_WINDOW_STATE_FULLSCREEN &&
            ++self->attempts_ < 20) {
          return G_SOURCE_CONTINUE;
        }
        self->waiting_ = 0;
        self->Shrink();
        return G_SOURCE_REMOVE;
      },
      this);
}

void MiniWindow::Shrink() {
  open_ = true;
  maximized_ = gtk_window_is_maximized(window_);
  if (maximized_) {
    gtk_window_unmaximize(window_);
  } else {
    normal_ = Geometry(window_);
  }
  const GdkRectangle rect = Placement();

  gtk_window_set_decorated(window_, FALSE);
  gtk_window_set_keep_above(window_, TRUE);
  GdkGeometry limits = {};
  limits.min_width = kMinWidth;
  limits.min_height = static_cast<int>(kMinWidth / aspect_);
  limits.min_aspect = limits.max_aspect = aspect_;
  gtk_window_set_geometry_hints(
      window_, nullptr, &limits,
      static_cast<GdkWindowHints>(GDK_HINT_MIN_SIZE | GDK_HINT_ASPECT));
  gtk_window_resize(window_, rect.width, rect.height);
  gtk_window_move(window_, rect.x, rect.y);
}

void MiniWindow::Close() {
  if (waiting_) g_source_remove(waiting_);
  waiting_ = 0;
  if (!open_) return;
  open_ = false;
  if (!gtk_window_is_maximized(window_)) last_ = Geometry(window_);

  gtk_window_set_geometry_hints(window_, nullptr, nullptr,
                                static_cast<GdkWindowHints>(0));
  gtk_window_set_keep_above(window_, FALSE);
  gtk_window_set_decorated(window_, TRUE);
  // Маленьке вікно могли розгорнути клавішами системи.
  if (!maximized_) gtk_window_unmaximize(window_);
  if (normal_.width > 0) {
    gtk_window_resize(window_, normal_.width, normal_.height);
    gtk_window_move(window_, normal_.x, normal_.y);
  }
  if (maximized_) gtk_window_maximize(window_);
}

void MiniWindow::Drag(int64_t hit) {
  if (!open_) return;
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(window_));
  GdkDevice* pointer = gdk_seat_get_pointer(
      gdk_display_get_default_seat(gdk_window_get_display(window)));
  // Кнопку вже могли відпустити, і вікно прилипло б до миші.
  GdkModifierType state;
  gdk_window_get_device_position(window, pointer, nullptr, nullptr, &state);
  if (!(state & GDK_BUTTON1_MASK)) return;
  int x, y;
  gdk_device_get_position(pointer, nullptr, &x, &y);

  ReleaseButton(pointer);
  const guint32 time = GDK_CURRENT_TIME;
  // Коди Windows: HTCAPTION, HTLEFT тощо.
  switch (hit) {
    case 2:
      gtk_window_begin_move_drag(window_, GDK_BUTTON_PRIMARY, x, y, time);
      break;
    case 10:
      gtk_window_begin_resize_drag(window_, GDK_WINDOW_EDGE_WEST,
                                   GDK_BUTTON_PRIMARY, x, y, time);
      break;
    case 11:
      gtk_window_begin_resize_drag(window_, GDK_WINDOW_EDGE_EAST,
                                   GDK_BUTTON_PRIMARY, x, y, time);
      break;
    case 12:
      gtk_window_begin_resize_drag(window_, GDK_WINDOW_EDGE_NORTH,
                                   GDK_BUTTON_PRIMARY, x, y, time);
      break;
    case 13:
      gtk_window_begin_resize_drag(window_, GDK_WINDOW_EDGE_NORTH_WEST,
                                   GDK_BUTTON_PRIMARY, x, y, time);
      break;
    case 14:
      gtk_window_begin_resize_drag(window_, GDK_WINDOW_EDGE_NORTH_EAST,
                                   GDK_BUTTON_PRIMARY, x, y, time);
      break;
    case 15:
      gtk_window_begin_resize_drag(window_, GDK_WINDOW_EDGE_SOUTH,
                                   GDK_BUTTON_PRIMARY, x, y, time);
      break;
    case 16:
      gtk_window_begin_resize_drag(window_, GDK_WINDOW_EDGE_SOUTH_WEST,
                                   GDK_BUTTON_PRIMARY, x, y, time);
      break;
    case 17:
      gtk_window_begin_resize_drag(window_, GDK_WINDOW_EDGE_SOUTH_EAST,
                                   GDK_BUTTON_PRIMARY, x, y, time);
      break;
  }
}

// Відпускання кнопки забере система, а без нього Flutter вважав би її
// натиснутою й пропустив наступний клік.
void MiniWindow::ReleaseButton(GdkDevice* pointer) {
  // Flutter слухає мишу у вкладеному GtkEventBox, а не в самому FlView.
  GtkWidget* target = nullptr;
  g_autoptr(GList) children = gtk_container_get_children(GTK_CONTAINER(view_));
  for (GList* child = children; child; child = child->next) {
    if (GTK_IS_EVENT_BOX(child->data)) target = GTK_WIDGET(child->data);
  }
  if (!target) target = GTK_WIDGET(view_);

  GdkEvent* event = gdk_event_new(GDK_BUTTON_RELEASE);
  GdkWindow* window = gtk_widget_get_window(target);
  event->button.window = GDK_WINDOW(g_object_ref(window));
  event->button.send_event = TRUE;
  event->button.time = g_get_monotonic_time() / 1000;
  event->button.button = GDK_BUTTON_PRIMARY;
  event->button.state = GDK_BUTTON1_MASK;
  gdk_window_get_device_position_double(window, pointer, &event->button.x,
                                        &event->button.y, nullptr);
  gdk_event_set_device(event, pointer);
  gdk_event_set_source_device(event, pointer);
  gtk_widget_event(target, event);
  gdk_event_free(event);
}
