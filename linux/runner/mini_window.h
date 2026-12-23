#ifndef RUNNER_MINI_WINDOW_H_
#define RUNNER_MINI_WINDOW_H_

#include <gtk/gtk.h>

// What to go back to when the mini player is closed.
struct MiniWindow {
  GtkWindow* window;
  gboolean active;
  gboolean was_maximized;
  int width;
  int height;

  // Resize in progress, see resize_cb().
  guint resize_timer;
  int target_width;
  int target_height;
  int attempts;
  int settled_checks;
  gboolean then_maximize;
};

// Size of the mini player.
constexpr int kMiniWindowWidth = 440;
constexpr int kMiniWindowHeight = 104;

// Shrinks |window| to a borderless box of the size above, with a transparent background so the content can have
// round corners.
void mini_window_enter(MiniWindow* self, GtkWindow* window);

// Brings back the title bar, size and maximized state from before.
void mini_window_leave(MiniWindow* self, GtkWindow* window);

// Stops a resize in progress, call before |window| goes away.
void mini_window_cancel(MiniWindow* self);

#endif  // RUNNER_MINI_WINDOW_H_
