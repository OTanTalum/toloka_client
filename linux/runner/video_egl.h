#ifndef RUNNER_VIDEO_EGL_H_
#define RUNNER_VIDEO_EGL_H_

// Додається до кожного файлу media_kit_video, див. linux/CMakeLists.txt.
//
// Плагін виводить відео через відеокарту, лише якщо в головному потоці активний
// контекст EGL від Flutter. Flutter 3.47 його там не лишає, тож відео малював би
// процесор: щонайбільше 1080p і без перетворення HDR. Тут плагін замість
// відсутнього контексту отримує запасний, з тими самими дисплеєм і параметрами.
//
// Насправді активним запасний контекст не стає: GTK у X11 малює через GLX, а два
// контексти в одному потоці не вживаються.

#include <epoxy/egl.h>
#include <gdk/gdk.h>
#include <gdk/gdkwayland.h>
#include <gdk/gdkx.h>

struct VideoEgl {
  EGLDisplay display = EGL_NO_DISPLAY;
  EGLContext context = EGL_NO_CONTEXT;

  static const VideoEgl& Get() {
    static const VideoEgl egl;
    return egl;
  }

  static EGLDisplay CurrentDisplay() {
    return eglGetCurrentContext() == EGL_NO_CONTEXT ? Get().display
                                                    : eglGetCurrentDisplay();
  }

  static EGLContext CurrentContext() {
    const EGLContext current = eglGetCurrentContext();
    return current == EGL_NO_CONTEXT ? Get().context : current;
  }

  static EGLBoolean MakeCurrent(EGLDisplay display, EGLSurface draw,
                                EGLSurface read, EGLContext context) {
    // GTK лишає свій контекст активним після малювання вікна, і EGL відмовив би.
    if (gdk_gl_context_get_current()) gdk_gl_context_clear_current();
    return eglMakeCurrent(
        display, draw, read,
        context == Get().context ? EGL_NO_CONTEXT : context);
  }

 private:
  // Те саме робить fl_opengl_manager.cc у Flutter; для того самого вікна EGL
  // повертає той самий дисплей.
  VideoEgl() {
    GdkDisplay* gdk = gdk_display_get_default();
    if (GDK_IS_WAYLAND_DISPLAY(gdk)) {
      display = eglGetPlatformDisplayEXT(
          EGL_PLATFORM_WAYLAND_EXT, gdk_wayland_display_get_wl_display(gdk),
          nullptr);
    } else if (GDK_IS_X11_DISPLAY(gdk)) {
      display = eglGetPlatformDisplayEXT(
          EGL_PLATFORM_X11_EXT, gdk_x11_display_get_xdisplay(gdk), nullptr);
    }
    if (display == EGL_NO_DISPLAY) return;
    eglBindAPI(EGL_OPENGL_ES_API);
    const EGLint config_attributes[] = {
        EGL_RED_SIZE,   8, EGL_GREEN_SIZE,   8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE,
        8,              EGL_DEPTH_SIZE, 8,   EGL_STENCIL_SIZE, 8, EGL_NONE};
    EGLConfig config = nullptr;
    EGLint count = 0;
    if (!eglChooseConfig(display, config_attributes, &config, 1, &count) ||
        count == 0) {
      return;
    }
    const EGLint context_attributes[] = {EGL_CONTEXT_CLIENT_VERSION, 2,
                                         EGL_NONE};
    context =
        eglCreateContext(display, config, EGL_NO_CONTEXT, context_attributes);
  }
};

// Назви з epoxy/egl.h — теж макроси.
#undef eglGetCurrentDisplay
#undef eglGetCurrentContext
#undef eglMakeCurrent
#define eglGetCurrentDisplay VideoEgl::CurrentDisplay
#define eglGetCurrentContext VideoEgl::CurrentContext
#define eglMakeCurrent VideoEgl::MakeCurrent

#endif  // RUNNER_VIDEO_EGL_H_
