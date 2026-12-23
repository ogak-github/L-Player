#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"
#include "mini_window.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;

  // Talks to MiniPlayerController and TitleBar on the Dart side.
  FlMethodChannel* window_channel;
  GtkWindow* window;
  FlView* view;
  // Keeps the engine alive until the main loop has ended. Flutter's task runner
  // can lose track of its timers when other threads post tasks, which happens
  // all the time while music plays. Such a timer crashes the app when it fires
  // after the engine was destroyed together with the window.
  FlEngine* engine;
  MiniWindow mini_window;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static void set_view_background(FlView* view, const gchar* color) {
  GdkRGBA rgba;
  gdk_rgba_parse(&rgba, color);
  fl_view_set_background_color(view, &rgba);
}

// Called when Dart calls a method on the window channel.
static void window_method_cb(FlMethodChannel* channel,
                             FlMethodCall* method_call,
                             gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  FlValue* args = fl_method_call_get_args(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (self->window == nullptr ||
      g_strcmp0(fl_method_call_get_name(method_call), "setMiniPlayer") != 0 ||
      fl_value_get_type(args) != FL_VALUE_TYPE_BOOL) {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  } else {
    if (fl_value_get_bool(args)) {
      // The mini player has round corners.
      set_view_background(self->view, "rgba(0,0,0,0)");
      mini_window_enter(&self->mini_window, self->window);
    } else {
      set_view_background(self->view, "#000000");
      mini_window_leave(&self->mini_window, self->window);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  }
  fl_method_call_respond(method_call, response, nullptr);
}

static void invoke_window_method(MyApplication* self, const gchar* method) {
  if (self->window_channel != nullptr) {
    fl_method_channel_invoke_method(self->window_channel, method, nullptr,
                                    nullptr, nullptr, nullptr);
  }
}

// Called when the mini player button in the title bar is clicked.
static void mini_button_cb(MyApplication* self) {
  invoke_window_method(self, "toggleMiniPlayer");
}

// Called when the settings button in the title bar is clicked.
static void settings_button_cb(MyApplication* self) {
  invoke_window_method(self, "openSettings");
}

// Adds a button next to minimize, maximize and close. Later ones end up
// further away from them.
static void add_title_button(GtkHeaderBar* header_bar,
                             const gchar* icon_name,
                             const gchar* tooltip,
                             GCallback clicked_cb,
                             MyApplication* self) {
  GtkWidget* button =
      gtk_button_new_from_icon_name(icon_name, GTK_ICON_SIZE_MENU);
  gtk_widget_set_tooltip_text(button, tooltip);
  gtk_widget_set_valign(button, GTK_ALIGN_CENTER);
  // Keyboard shortcuts only work while the Flutter view has the focus.
  gtk_widget_set_can_focus(button, FALSE);
  gtk_style_context_add_class(gtk_widget_get_style_context(button),
                              "titlebutton");
  g_signal_connect_swapped(button, "clicked", clicked_cb, self);
  gtk_widget_show(button);
  gtk_header_bar_pack_end(header_bar, button);
}

static void window_destroy_cb(MyApplication* self) {
  mini_window_cancel(&self->mini_window);
  g_clear_object(&self->window_channel);
  self->window = nullptr;
  self->view = nullptr;
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "lplayer");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

    add_title_button(header_bar, "view-restore-symbolic", "Mini player (M)",
                     G_CALLBACK(mini_button_cb), self);
    add_title_button(header_bar, "emblem-system-symbolic", "Settings (Ctrl+,)",
                     G_CALLBACK(settings_button_cb), self);
  } else {
    gtk_window_set_title(window, "lplayer");
  }

  gtk_window_set_default_size(window, 1280, 720);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  set_view_background(view, "#000000");
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  self->window = window;
  self->view = view;
  g_set_object(&self->engine, fl_view_get_engine(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "lplayer/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->window_channel,
                                            window_method_cb, self, nullptr);
  g_signal_connect_swapped(window, "destroy", G_CALLBACK(window_destroy_cb),
                           self);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Loads the window icon from the data folder next to the executable.
static void set_window_icon() {
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe == nullptr) {
    return;
  }
  g_autofree gchar* dir = g_path_get_dirname(exe);
  g_autofree gchar* path = g_build_filename(dir, "data", "icon.png", nullptr);
  g_autoptr(GError) error = nullptr;
  if (!gtk_window_set_default_icon_from_file(path, &error)) {
    g_warning("Failed to load the window icon: %s", error->message);
  }
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);

  // GTK is only initialized after the parent startup.
  set_window_icon();
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->window_channel);
  // The main loop is over here, so no timer can fire anymore.
  g_clear_object(&self->engine);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
