#include <gtk/gtk.h>

#include "my_application.h"

int main(int argc, char** argv) {
  // У Wayland застосунок не може сам стати поверх усіх вікон чи вибрати собі
  // місце, а маленькому вікну потрібне і те, і те. Тому спершу XWayland; інше
  // можна задати змінною GDK_BACKEND.
  gdk_set_allowed_backends("x11,*");
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
