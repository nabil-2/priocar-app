package local.priocar.projectiontest;

import android.app.Instrumentation;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.content.pm.ServiceInfo;
import android.content.res.XmlResourceParser;
import android.graphics.Bitmap;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.hardware.display.DisplayManager;
import android.media.Image;
import android.media.ImageReader;
import android.os.Bundle;
import android.os.SystemClock;
import android.util.Base64;
import android.util.Log;
import android.view.Display;
import android.view.Surface;

import java.io.ByteArrayOutputStream;
import java.lang.reflect.Method;
import java.nio.ByteBuffer;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicReference;

/** Exercises the installed renderer using a real Android surface, without binding an Auto host. */
public final class ProjectionCheck extends Instrumentation {
    private static final String PKG = "de.nabil.priocar";
    private static final String CAR = "androidx.car.app.";
    private final StringBuilder trace = new StringBuilder();
    private Context app;
    private DisplayManager displays;
    private Object projection;
    private String vehicle;
    private int bodyColor;
    private Class<?> container, renderer;
    private Method update, stationaryUpdate;

    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        String selection = args == null ? null : args.getString("vehicle");
        if ("1".equals(selection)) vehicle = "spider";
        if ("golf6r".equals(selection)) vehicle = "golf6r";
        if ("golf6r-red".equals(selection)) {
            vehicle = "golf6r";
            bodyColor = 0xed1120;
        }
        start();
    }

    private static void check(boolean ok, String message) {
        if (!ok) throw new AssertionError(message);
    }

    private interface Job { void run() throws Exception; }
    private void main(Job job) throws Exception {
        AtomicReference<Throwable> error = new AtomicReference<>();
        runOnMainSync(() -> {
            try { job.run(); }
            catch (Throwable t) { error.set(t); }
        });
        if (error.get() != null) throw new Exception(error.get());
    }

    private void service(Intent intent, String name) {
        for (ResolveInfo match : app.getPackageManager().queryIntentServices(intent.setPackage(PKG), 0)) {
            ServiceInfo info = match.serviceInfo;
            if (info.enabled && info.exported && info.name.equals(PKG + "." + name)) return;
        }
        throw new AssertionError("Missing or unavailable exported service " + name);
    }

    private void manifest() throws Exception {
        PackageManager pm = app.getPackageManager();
        PackageInfo info = pm.getPackageInfo(PKG, PackageManager.GET_META_DATA | PackageManager.GET_PERMISSIONS);
        List<String> permissions = Arrays.asList(info.requestedPermissions);
        check(permissions.contains(CAR + "NAVIGATION_TEMPLATES"), "Missing navigation templates");
        check(permissions.contains(CAR + "ACCESS_SURFACE"), "Missing surface permission");
        Bundle meta = info.applicationInfo.metaData;
        check(meta.getInt(CAR + "minCarApiLevel") > 0, "Missing minimum car API level");
        int descriptor = meta.getInt("com.google.android.gms.car.application");
        Set<String> uses = new HashSet<>();
        try (XmlResourceParser xml = app.getResources().getXml(descriptor)) {
            while (xml.next() != XmlResourceParser.END_DOCUMENT) {
                if (xml.getEventType() != XmlResourceParser.START_TAG) continue;
                if (xml.getDepth() == 1) check("automotiveApp".equals(xml.getName()), "Bad descriptor");
                if (xml.getDepth() == 2 && "uses".equals(xml.getName())) {
                    uses.add(xml.getAttributeValue(null, "name"));
                }
            }
        }
        check(uses.contains("template") && uses.contains("media"), "Missing descriptor capabilities");
        service(new Intent(CAR + "CarAppService").addCategory(CAR + "category.NAVIGATION"), "PrioCarService");
        service(new Intent("android.media.browse.MediaBrowserService"), "CarMedia");
        trace.append("Navigation and media services, permissions and descriptor verified\n");
    }

    private Class<?> type(String name) throws Exception {
        return app.getClassLoader().loadClass(PKG + "." + name);
    }

    private Object point(double lat, double lon) throws Exception {
        return type("RoadPoint").getConstructor(double.class, double.class).newInstance(lat, lon);
    }

    private Object pin(String name, Object location, String icon, int level, double angle) throws Exception {
        return type("RoadPin").getConstructor(String.class, type("RoadPoint"), String.class,
            int.class, double.class).newInstance(name, location, icon, level, angle);
    }

    // Invented route, speed and signal state for a short eastbound drive through central Hamburg.
    private Object scene(boolean night, boolean focus, double speed) throws Exception {
        Object here = point(53.547504, 9.987369);
        Object light = point(53.54737, 9.98841);
        Object warning = point(53.54709, 9.99016);
        Object goal = point(53.54688, 9.99225);
        Object camera = type("RoadCamera").getConstructor(type("RoadPoint"), double.class,
            double.class, double.class, boolean.class, boolean.class)
            .newInstance(here, 16.8, 104.0, 40.0, true, false);
        List<Object> pins = Arrays.asList(
            pin("active", warning, "active", 2, 0),
            pin("light", light, night ? "green" : "red", 3, 0),
            pin("goal", goal, "goal", 4, 0),
            pin("car", here, "car", 5, 104));
        List<Object> path = Arrays.asList(here, light, warning,
            point(53.54698, 9.99102), goal);
        if (vehicle != null) {
            return type("RoadFrame").getConstructor(type("RoadCamera"), List.class, List.class,
                String.class, boolean.class, float.class, float.class, double.class,
                boolean.class, boolean.class, int.class, int.class)
                .newInstance(camera, pins, path, vehicle, focus, 0f, 0f, speed,
                    false, false, 0, bodyColor);
        }
        return type("RoadFrame").getConstructor(type("RoadCamera"), List.class, List.class)
            .newInstance(camera, pins, path);
    }

    private Object panel(boolean night) throws Exception {
        Map<String,Object> data = new HashMap<>();
        data.put("signal", night ? "green" : "red");
        data.put("seconds", night ? 14 : 18);
        data.put("bound", night ? "min" : "max");
        data.put("kmh", night ? 23 : 32);
        data.put("metres", 190);
        data.put("street", "Willy-Brandt-Straße");
        data.put("direction", 104.0);
        Object companion = type("PanelFrame").getField("Companion").get(null);
        return companion.getClass().getMethod("read", Map.class).invoke(companion, data);
    }

    private static Bitmap copy(Image image) {
        int w = image.getWidth(), h = image.getHeight();
        Image.Plane plane = image.getPlanes()[0];
        check(plane.getPixelStride() == 4, "Expected RGBA pixels");
        ByteBuffer pixels = plane.getBuffer();
        int stride = plane.getRowStride();
        // Android may pad rows, including a different allocation size on the last row.
        if (stride != w * 4) {
            ByteBuffer packed = ByteBuffer.allocateDirect(w * h * 4);
            for (int row = 0; row < h; row++) {
                int start = row * stride;
                pixels.limit(start + w * 4);
                pixels.position(start);
                packed.put(pixels);
            }
            packed.flip();
            pixels = packed;
        }
        Bitmap frame = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
        frame.copyPixelsFromBuffer(pixels);
        return frame;
    }

    private static boolean near(int color, int rgb) {
        return Math.abs(((color >> 16) & 255) - (rgb >> 16)) <= 12
            && Math.abs(((color >> 8) & 255) - ((rgb >> 8) & 255)) <= 12
            && Math.abs((color & 255) - (rgb & 255)) <= 12;
    }

    private static final class Counts {
        int badge, signal, route, goal, camera, waiting, body, largeBody;
        Counts(Bitmap frame, boolean night, boolean golf) {
            int width = frame.getWidth(), height = frame.getHeight();
            int[] row = new int[width];
            for (int y = 0; y < height; y += 2) {
                frame.getPixels(row, 0, width, 0, y, width, 1);
                for (int x = 0; x < width; x += 2) {
                    int color = row[x];
                    if ((color >>> 24) < 200) continue;
                    if (near(color, 0xe6edf2)) waiting++;
                    if (near(color, night ? 0x439aff : 0x267bff)) route++;
                    // Only the route corridor. Exclude the status panel and
                    // the red traffic lamp below the camera in the day scene.
                    if (Math.abs(x - width / 2) < width / 12) {
                        if (y < height / 4 && near(color, 0xee304a)) goal++;
                        if (y > height / 4 && y < height / 2 && near(color, 0xffcc51)) camera++;
                    }
                    int r = (color >> 16) & 255;
                    int g = (color >> 8) & 255, b = color & 255;
                    // The Golf's deeper blue must remain distinct from the
                    // bright blue route line and the default navigation arrow.
                    boolean paint = golf
                        ? b > 82 && b < 213 && r >= 18 && b > r + 60 && b > 1.53 * g && b > 1.9 * r
                        : r > 110 && r > 1.65 * g && r > 1.45 * b;
                    if (paint) {
                        if (Math.abs(x - width / 2) < width / 20 && y > height * (golf ? .64 : .60)
                            && y < height * (golf ? .74 : .77)) body++;
                        // The close view reserves the top-right badge to its right.
                        // Skip the upper edge where the large traffic light sits.
                        if (x > width * .20 && x < width * .64 && y > height * .28 && y < height * .77) largeBody++;
                    }
                    if (x < width / 2 || y > height / 2) continue;
                    if (near(color, 0x102331)) badge++;
                    if (near(color, night ? 0x5aecb2 : 0xff7772)) signal++;
                }
            }
        }
        boolean live() { return badge > 300 && signal >= 5 && route > 12 && goal > 8 && camera > 8; }
        boolean cleared(int area) { return badge < 20 && route < 5 && goal == 0 && camera == 0 && waiting > area / 6; }
        @Override public String toString() {
            return "badge=" + badge + " signal=" + signal + " route=" + route
                + " goal=" + goal + " camera=" + camera + " body=" + body + " large=" + largeBody
                + " waiting=" + waiting;
        }
    }

    private Bitmap capture(ImageReader reader, Object frame, Object panel, boolean night, boolean close) throws Exception {
        boolean clear = frame == null;
        long start = SystemClock.elapsedRealtime(), nextUpdate = start;
        long timeout = clear ? 4500 : 16000;
        Bitmap candidate = null;
        Counts last = null;
        while (SystemClock.elapsedRealtime() - start < timeout) {
            long now = SystemClock.elapsedRealtime();
            if (now >= nextUpdate) {
                boolean initial = nextUpdate == start;
                main(() -> {
                    if (close) {
                        stationaryUpdate.invoke(projection, frame, panel, night, true);
                        // Simulate only the callback after host approval. This
                        // instrumentation is not connected to a car or host.
                        if (night && initial) renderer.getMethod("startOrbit").invoke(projection);
                        check((boolean) renderer.getMethod("getFocused").invoke(projection), "No close-up");
                    } else update.invoke(projection, frame, panel, night);
                });
                nextUpdate = now + 800; // Keep the synthetic panel fresh while tiles arrive.
            }
            try (Image image = reader.acquireLatestImage()) {
                if (image != null) {
                    Bitmap current = copy(image);
                    last = new Counts(current, night, "golf6r".equals(vehicle) && bodyColor == 0);
                    boolean expected = clear ? last.cleared(current.getWidth() * current.getHeight())
                        : close ? now - start > 2400 && last.badge > 300 && last.signal >= 5 && last.largeBody >= 500
                        : last.live() && (vehicle == null || last.body >= 14);
                    if (expected) {
                        if (candidate != null) candidate.recycle();
                        candidate = current;
                    } else current.recycle();
                }
            }
            if (candidate != null && (clear || now - start >= 4200)) {
                trace.append(clear ? "Waiting " : close ? "Close-up " : "Projected ").append(last).append('\n');
                return candidate;
            }
            SystemClock.sleep(90);
        }
        throw new AssertionError((clear ? "Waiting screen" : "Projected scene") + " missing, last " + last);
    }

    private void publish(String size, Bitmap frame) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        check(frame.compress(Bitmap.CompressFormat.PNG, 100, out), "PNG encoding failed");
        byte[] bytes = out.toByteArray();
        for (int i = 0; i < bytes.length; i += 12000) {
            Bundle result = new Bundle();
            String chunk = Base64.encodeToString(bytes, i, Math.min(12000, bytes.length-i), Base64.NO_WRAP);
            result.putString("stream", "\n@FRAME " + size + " " + i + " " + chunk + "\n");
            sendStatus(1, result);
        }
    }

    private Set<Integer> displayIds() {
        Set<Integer> ids = new HashSet<>();
        for (Display display : displays.getDisplays()) ids.add(display.getDisplayId());
        return ids;
    }

    private void screen(int w, int h, int dpi, boolean night) throws Exception {
        String size = w + "x" + h;
        trace.append(size).append(night ? " night\n" : " day\n");
        Set<Integer> initial = displayIds();
        Object frame = scene(night, false, 6.0), panel = panel(night);
        try (ImageReader reader = ImageReader.newInstance(w, h, PixelFormat.RGBA_8888, 3)) {
            Object target = container.getConstructor(Surface.class, int.class, int.class, int.class)
                .newInstance(reader.getSurface(), w, h, dpi);
            try {
                main(() -> {
                    renderer.getMethod("onSurfaceAvailable", container).invoke(projection, target);
                    renderer.getMethod("onVisibleAreaChanged", Rect.class)
                        .invoke(projection, new Rect(0, 0, w, h));
                    renderer.getMethod("onStableAreaChanged", Rect.class)
                        .invoke(projection, new Rect(0, 0, w, h));
                });
                Bitmap shot = capture(reader, frame, panel, night, false);
                publish(size, shot);
                shot.recycle();
                if (vehicle != null) {
                    // Simulate a host reserving part of the landscape map.
                    main(() -> {
                        renderer.getMethod("onVisibleAreaChanged", Rect.class)
                            .invoke(projection, new Rect(w / 12, 0, w - w / 30, h));
                        renderer.getMethod("onStableAreaChanged", Rect.class)
                            .invoke(projection, new Rect(0, h / 20, w, h - h / 20));
                    });
                    Object stopped = scene(night, !night, 0.0);
                    Bitmap detail = capture(reader, stopped, panel, night, true);
                    publish(size + "-focus", detail);
                    detail.recycle();
                    main(() -> {
                        if (!night) {
                            renderer.getMethod("dismissFocus").invoke(projection);
                            stationaryUpdate.invoke(projection, stopped, panel, night, true);
                            check(!(boolean) renderer.getMethod("getFocused").invoke(projection),
                                "Auto close-up returned after dismissal");
                        }
                        // A speed sample takes precedence over stale permission.
                        stationaryUpdate.invoke(projection, scene(night, true, 4.0), panel, night, true);
                        check(!(boolean) renderer.getMethod("getFocused").invoke(projection),
                            "Close-up survived movement");
                        check(!(boolean) renderer.getMethod("getCanOrbit").invoke(projection),
                            "Manual orbit available while moving");
                        renderer.getMethod("onVisibleAreaChanged", Rect.class)
                            .invoke(projection, new Rect(0, 0, w, h));
                        renderer.getMethod("onStableAreaChanged", Rect.class)
                            .invoke(projection, new Rect(0, 0, w, h));
                    });
                    capture(reader, frame, panel, night, false).recycle();
                }
                Set<Integer> attached = displayIds();
                attached.removeAll(initial);
                check(!attached.isEmpty(), "No virtual display attached");
                main(() -> {
                    renderer.getMethod("zoom", double.class).invoke(projection, 1.0);
                    renderer.getMethod("recenter").invoke(projection);
                });
                capture(reader, null, null, false, false).recycle();
            } finally {
                main(() -> renderer.getMethod("onSurfaceDestroyed", container).invoke(projection, target));
            }
            long deadline = SystemClock.elapsedRealtime() + 3000;
            while (!initial.containsAll(displayIds()) && SystemClock.elapsedRealtime() < deadline) {
                SystemClock.sleep(50);
            }
            check(initial.containsAll(displayIds()), "Virtual display still attached after destruction");
        }
    }

    private void checks() throws Exception {
        app = getTargetContext().getApplicationContext();
        check(PKG.equals(app.getPackageName()), "Wrong target");
        manifest();
        displays = app.getSystemService(DisplayManager.class);
        container = app.getClassLoader().loadClass(CAR + "SurfaceContainer");
        renderer = type("ProjectionMap");
        update = renderer.getMethod("update", type("RoadFrame"), type("PanelFrame"), boolean.class);
        if (vehicle != null) stationaryUpdate = renderer.getMethod("update", type("RoadFrame"),
            type("PanelFrame"), boolean.class, boolean.class);
        main(() -> projection = renderer.getConstructor(Context.class).newInstance(app));
        try {
            screen(800, 480, 160, false);
            screen(1280, 720, 240, true);
        } finally {
            main(() -> renderer.getMethod("close").invoke(projection));
        }
    }

    @Override public void onStart() {
        boolean ok = false;
        try {
            checks();
            trace.append("PRIOCAR_PROJECTION_PASSED\n");
            ok = true;
        } catch (Throwable t) {
            trace.append(Log.getStackTraceString(t));
        }
        Bundle result = new Bundle();
        result.putString("stream", "\n" + trace);
        finish(ok ? -1 : 0, result);
    }
}
