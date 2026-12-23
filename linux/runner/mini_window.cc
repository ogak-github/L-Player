#include "mini_window.h"

static const char kStyleClass[] = "lplayer-mini";

// Without this GTK paints the theme's background, border and shadow around
// the round corners.
static const char kCss[] =
    "window.lplayer-mini, window.lplayer-mini decoration {"
    "  background: transparent;"
    "  border: none;"
    "  box-shadow: none;"
    "}";

static void install_css() {
  static gboolean installed = FALSE;
  if (installed) return;
  installed = TRUE;
  g_autoptr(GtkCssProvider) provider = gtk_css_provider_new();
  gtk_css_provider_load_from_data(provider, kCss, -1, nullptr);
  // Above the user's own theme tweaks, they would break the corners.
  gtk_style_context_add_provider_for_screen(
      gdk_screen_get_default(), GTK_STYLE_PROVIDER(provider),
      GTK_STYLE_PROVIDER_PRIORITY_USER + 1);
}

static void set_titlebar_visible(GtkWindow* window, gboolean visible) {
  GtkWidget* titlebar = gtk_window_get_titlebar(window);
  if (titlebar != nullptr) {
    gtk_widget_set_visible(titlebar, visible);
  } else {
    gtk_window_set_decorated(window, visible);
  }
}

// Resizing right after changing the decorations or the maximized state often
// ends up at the wrong size on Wayland: the compositor may still send the old
// size, and GTK updates the shadow margins a frame later. So check and repeat
// until the size stays right.
static gboolean resize_cb(gpointer data) {
  MiniWindow* self = static_cast<MiniWindow*>(data);
  int width, height;
  gtk_window_get_size(self->window, &width, &height);
  gboolean settled = !gtk_window_is_maximized(self->window) &&
                     width == self->target_width &&
                     height == self->target_height;
  self->settled_checks = settled ? self->settled_checks + 1 : 0;
  if (self->settled_checks < 3 && ++self->attempts < 40) {
    if (!settled) {
      gtk_window_resize(self->window, self->target_width, self->target_height);
    }
    return G_SOURCE_CONTINUE;
  }
  self->resize_timer = 0;
  if (self->then_maximize) gtk_window_maximize(self->window);
  return G_SOURCE_REMOVE;
}

static void start_resize(MiniWindow* self,
                         int width,
                         int height,
                         gboolean then_maximize) {
  mini_window_cancel(self);
  self->target_width = width;
  self->target_height = height;
  self->then_maximize = then_maximize;
  self->attempts = 0;
  self->settled_checks = 0;
  gtk_window_resize(self->window, width, height);
  self->resize_timer = g_timeout_add(50, resize_cb, self);
}

void mini_window_cancel(MiniWindow* self) {
  if (self->resize_timer == 0) return;
  g_source_remove(self->resize_timer);
  self->resize_timer = 0;
}

void mini_window_enter(MiniWindow* self, GtkWindow* window) {
  if (self->active) return;
  self->active = TRUE;
  self->window = window;
  // Still growing back from last time: the saved size is the right one.
  if (self->resize_timer == 0) {
    self->was_maximized = gtk_window_is_maximized(window);
    if (self->was_maximized) {
      // The size is the maximized one now, use the initial size afterwards.
      self->width = 1280;
      self->height = 720;
    } else {
      gtk_window_get_size(window, &self->width, &self->height);
    }
  }

  install_css();
  gtk_style_context_add_class(gtk_widget_get_style_context(GTK_WIDGET(window)),
                              kStyleClass);
  set_titlebar_visible(window, FALSE);
  // Only works on X11, Wayland leaves this to the user (window menu).
  gtk_window_set_keep_above(window, TRUE);
  // Stays resizable: GTK ignores the new size on Wayland otherwise.
  if (self->was_maximized) gtk_window_unmaximize(window);
  start_resize(self, kMiniWindowWidth, kMiniWindowHeight, FALSE);
}

void mini_window_leave(MiniWindow* self, GtkWindow* window) {
  if (!self->active) return;
  self->active = FALSE;

  gtk_window_set_keep_above(window, FALSE);
  gtk_style_context_remove_class(
      gtk_widget_get_style_context(GTK_WIDGET(window)), kStyleClass);
  set_titlebar_visible(window, TRUE);
  start_resize(self, self->width, self->height, self->was_maximized);
}
