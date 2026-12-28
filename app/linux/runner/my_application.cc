#include "my_application.h"

#include <cairo.h>
#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// 当前小卡窗口与输入形状通道。窗口尺寸恒定，整个生命周期只有一次 activate。
static GtkWindow* g_window = nullptr;
static FlMethodChannel* g_shape_channel = nullptr;

static int get_int_arg(FlValue* args, const gchar* key, int fallback) {
  FlValue* v = fl_value_lookup_string(args, key);
  if (v == nullptr || fl_value_get_type(v) != FL_VALUE_TYPE_INT) {
    return fallback;
  }
  return static_cast<int>(fl_value_get_int(v));
}

// Dart 侧切换展开/收起或移动卡片时调用：把窗口的「输入区域」限制为卡片矩形，
// 让 640x620 透明画布上其余部分点击穿透到桌面（Xwayland 的 SHAPE 扩展）。
static void shape_method_call_cb(FlMethodChannel* channel,
                                 FlMethodCall* method_call,
                                 gpointer user_data) {
  (void)channel;
  (void)user_data;
  FlValue* args = fl_method_call_get_args(method_call);
  const int x = get_int_arg(args, "x", 0);
  const int y = get_int_arg(args, "y", 0);
  const int w = get_int_arg(args, "w", 0);
  const int h = get_int_arg(args, "h", 0);

  if (g_window != nullptr) {
    GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(g_window));
    if (gdk_window != nullptr) {
      if (w > 0 && h > 0) {
        cairo_rectangle_int_t rect = {x, y, w, h};
        cairo_region_t* region = cairo_region_create_rectangle(&rect);
        gdk_window_input_shape_combine_region(gdk_window, region, 0, 0);
        cairo_region_destroy(region);
      } else {
        // 空矩形 = 恢复整窗接收输入（正常路径不会走到）。
        gdk_window_input_shape_combine_region(gdk_window, nullptr, 0, 0);
      }
    }
  }

  g_autoptr(GError) error = nullptr;
  g_autoptr(FlValue) result = fl_value_new_bool(TRUE);
  if (!fl_method_call_respond_success(method_call, result, &error)) {
    g_warning("Failed to respond to setInputShape: %s", error->message);
  }
}

static void setup_shape_channel(FlView* view, GtkWindow* window) {
  g_window = window;
  FlBinaryMessenger* messenger =
      fl_engine_get_binary_messenger(fl_view_get_engine(view));
  FlStandardMethodCodec* codec = fl_standard_method_codec_new();
  g_shape_channel = fl_method_channel_new(messenger, "cn.yuyan/window_shape",
                                          FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      g_shape_channel, shape_method_call_cb, nullptr, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  g_window = window;

  // 雨燕消息中心是无边框置顶小卡：不要 GtkHeaderBar（frameless 后会残留），
  // 窗口装饰由 window_manager 的 setAsFrameless 统一关掉。
  gtk_window_set_title(window, "雨燕 · 消息中心");

  // 真透明画布：GTK 使用带 alpha 的 RGBA visual，配合透明首帧背景，
  // 让 Flutter 未绘制的区域真正透明、圆角卡片直接浮在角落。
  // 关键：窗口尺寸恒为 640x620，永不 resize —— Xwayland 软件渲染下
  // 透明窗口 resize 会触发 "Timed out waiting for OpenGL frame of size ..."，
  // 展开/收起改为只在画布内切换卡片布局。
  GdkScreen* screen = gtk_widget_get_screen(GTK_WIDGET(window));
  GdkVisual* rgba_visual = gdk_screen_get_rgba_visual(screen);
  if (rgba_visual != nullptr) {
    gtk_widget_set_visual(GTK_WIDGET(window), rgba_visual);
  }
  gtk_window_set_default_size(window, 640, 620);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#00000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  setup_shape_channel(view, window);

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

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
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
