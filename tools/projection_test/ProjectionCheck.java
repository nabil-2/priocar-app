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
    private boolean landmarks;
    private Class<?> container, renderer;
    private Method update, focusUpdate;

    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        landmarks = args != null && "1".equals(args.getString("landmarks"));
        String selection = args == null ? null : args.getString("vehicle");
        if ("1".equals(selection)) vehicle = "spider";
        if ("golf6r".equals(selection)) vehicle = "golf6r";
        if ("golf6r-red".equals(selection) || "lc70-red".equals(selection)) {
            vehicle = selection.substring(0, selection.indexOf('-'));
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
                        // RoadIcons.destination uses a solid red shell. Sample
                        // its fill, excluding the dark centre and soft shadow.
                        if (y < height / 4 && near(color, 0xea4335)) goal++;
                        // The triangle ends at the warning location. Its red
                        // differs from both the goal and the traffic signal.
                        if (y > height / 5 && y < height / 2 && near(color, 0xe52234)) camera++;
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
        boolean closeUp() { return badge > 300 && signal >= 5 && largeBody >= 500; }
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
                        focusUpdate.invoke(projection, frame, panel, night, true);
                        // Day uses the red-light trigger. At night the test
                        // invokes the explicit button action only once.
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
                        : close ? now - start > 2400 && last.closeUp()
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

    // Measure the actual image, independently of the camera request. Both
    // fixtures have an eastbound route below the panel. The warning triangle
    // is 83% along the full longitude interval, 57% along the remaining one.
    // Require the western portion of the blue line too. An old heading-up
    // frame, a partial tile repaint or a still rotating camera is not enough.
    private static boolean overviewVisible(Bitmap shot, boolean full, boolean night) {
        int width = shot.getWidth(), height = shot.getHeight();
        int[] row = new int[width];
        int goal = 0, triangle = 0, western = 0, unlit = 0;
        long goalX = 0, triangleX = 0;
        double low = full ? .53 : .38, high = full ? .61 : .47;
        for (int y = height / 5; y < height * .78; y += 2) {
            shot.getPixels(row, 0, width, 0, y, width, 1);
            for (int x = width / 8; x < width * .73; x += 2) {
                int color = row[x];
                if ((color >>> 24) < 200) continue;
                if (x > width * .62 && y > height * .43 && y < height * .68
                    && near(color, 0xea4335)) {
                    goal++;
                    goalX += x;
                }
                if (x > width * low && x < width * high && y > height * .40
                    && y < height * .64 && near(color, 0xe52234)) {
                    triangle++;
                    triangleX += x;
                }
                if (x < width * .165) {
                    // The lamp at the beginning of the remaining route
                    // adds white light to blue. Its green channel follows
                    // the blend of (67,154,255) and (255,255,255).
                    int r = (color >> 16) & 255, g = (color >> 8) & 255, b = color & 255;
                    boolean lit = night && !full && b >= 245 && r >= 67 && r <= 194
                        && Math.abs(g - (154 + (r-67) * 101.0 / 188)) <= 12;
                    if (lit || near(color, night ? 0x439aff : 0x267bff)) western++;
                }
                if (x > width * .28 && x < width * .35
                    && near(color, night ? 0x439aff : 0x267bff)) unlit++;
            }
        }
        // The fixed test displays reserve 200 dp at the right and 68 dp
        // on either side of the fitted route. Reject a partial rotation
        // even if the two symbols have already entered their sample boxes.
        double dp = night ? 1.5 : 1.0;
        double east = width - 268 * dp, west = 68 * dp;
        double fraction = full ? (9.99016-9.97990)/(9.99225-9.97990)
            : (9.99016-9.987369)/(9.99225-9.987369);
        double warning = west + fraction * (east-west);
        return goal > 12 && triangle > 8 && western > 10 && unlit > 10
            && Math.abs(goalX / (double) goal - east) <= 8 * dp
            && Math.abs(triangleX / (double) triangle - warning) <= 8 * dp;
    }

    // Exercise both overview choices through the same map action as the host.
    private void overviews(String size, ImageReader reader, Object frame, Object panel, boolean night) throws Exception {
        Method set = renderer.getMethod("update", type("RoadFrame"), type("PanelFrame"),
            boolean.class, boolean.class, List.class);
        Method next = renderer.getMethod("cycle");
        List<Object> all = Arrays.asList(point(53.54910, 9.97990), point(53.54845, 9.98312),
            point(53.547504, 9.987369), point(53.54737, 9.98841), point(53.54709, 9.99016),
            point(53.54698, 9.99102), point(53.54688, 9.99225));
        Bitmap previous = null;
        for (String mode : new String[]{"full", "remaining"}) {
            main(() -> {
                set.invoke(projection, frame, panel, night, false, all);
                next.invoke(projection);
            });
            Bitmap shot = null;
            long started = SystemClock.elapsedRealtime();
            long refresh = started + 900;
            boolean ready = false;
            // A software-rendered virtual display can drain frames long
            // after the UI animator finishes. Keep the synthetic fix fresh
            // without repeating the overview action or the camera command.
            while (SystemClock.elapsedRealtime() - started < 25000) {
                long now = SystemClock.elapsedRealtime();
                if (now >= refresh) {
                    main(() -> set.invoke(projection, frame, panel, night, false, all));
                    refresh = now + 900;
                }
                try (Image image = reader.acquireLatestImage()) {
                    if (image != null) {
                        if (shot != null) shot.recycle();
                        shot = copy(image);
                        ready = overviewVisible(shot, "full".equals(mode), night);
                    }
                }
                if (ready && now - started >= 1800) break;
                SystemClock.sleep(65);
            }
            check(shot != null, "Missing " + mode + " projection");
            if (!ready) publish(size + "-" + mode, shot);
            check(ready, "Wrong route, goal or warning position on " + mode + " overview at " + size);
            trace.append(mode).append(" overview verified after ")
                .append(SystemClock.elapsedRealtime() - started).append(" ms\n");
            if (previous != null) {
                check(!previous.sameAs(shot), "Route overview did not change");
                previous.recycle();
            }
            publish(size + "-" + mode, shot);
            previous = shot;
        }
        previous.recycle();
        main(() -> next.invoke(projection));
    }

    private Bitmap rotateStopped(ImageReader reader, Object stopped, Object panel, Bitmap before)
            throws Exception {
        Method scroll = renderer.getMethod("onScroll", float.class, float.class);
        Method focused = renderer.getMethod("getFocused");
        main(() -> {
            focusUpdate.invoke(projection, stopped, panel, true, true);
            check((boolean) focused.invoke(projection), "Stationary orbit ended before drag");
        });
        // Host distances are opposite to the finger. Drag left and down, with
        // several updates beyond the pinch grace period, then let go.
        for (int step = 0; step < 6; step++) {
            main(() -> scroll.invoke(projection, 60f, -18f));
            SystemClock.sleep(28);
            try (Image ignored = reader.acquireLatestImage()) { /* drain in-flight frames */ }
        }
        long start = SystemClock.elapsedRealtime();
        // Hold the stationary view beyond the former 11 s limit. Keep the
        // synthetic fix fresh throughout without requesting another orbit.
        final long holdMillis = 12000;
        long nextUpdate = start;
        Counts last = null;
        while (SystemClock.elapsedRealtime() - start < holdMillis + 2400) {
            long now = SystemClock.elapsedRealtime();
            if (now >= nextUpdate) {
                main(() -> {
                    check((boolean) focused.invoke(projection),
                        "Stationary orbit ended " + (now - start) + " ms after host drag");
                    focusUpdate.invoke(projection, stopped, panel, true, true);
                });
                nextUpdate = now + 550;
            }
            try (Image image = reader.acquireLatestImage()) {
                if (image != null && now - start >= holdMillis) {
                    Bitmap rotated = copy(image);
                    last = new Counts(rotated, true, "golf6r".equals(vehicle) && bodyColor == 0);
                    if (last.closeUp() && !before.sameAs(rotated)) {
                        main(() -> check((boolean) focused.invoke(projection), "Rotated view lost focus"));
                        trace.append("Stationary drag held for ").append(now - start)
                            .append(" ms ").append(last).append('\n');
                        return rotated;
                    }
                    rotated.recycle();
                }
            }
            SystemClock.sleep(65);
        }
        throw new AssertionError("Missing rotated close-up after host scroll, last " + last);
    }

    private void movingOrbit(ImageReader reader, Object panel, boolean night) throws Exception {
        Method focused = renderer.getMethod("getFocused");
        Method available = renderer.getMethod("getCanOrbit");
        Method startOrbit = renderer.getMethod("startOrbit");
        Object moving = scene(night, false, 4.0);
        main(() -> {
            if (night) {
                check((boolean) focused.invoke(projection), "Stationary orbit ended before motion");
            }
            // Pulling away ends a stationary orbit. A stale red-light request
            // cannot then start another, even with a valid moving fix.
            focusUpdate.invoke(projection, moving, panel, night, true);
            check(!(boolean) focused.invoke(projection), "Stationary orbit survived motion");
            focusUpdate.invoke(projection, scene(night, true, 4.0), panel, night, true);
            check(!(boolean) focused.invoke(projection), "Automatic orbit opened in motion");
            check((boolean) available.invoke(projection), "Missing manual orbit with valid speed");
            focusUpdate.invoke(projection, moving, panel, night, true);
            startOrbit.invoke(projection);
            check((boolean) focused.invoke(projection), "Explicit moving orbit did not open");
        });

        // Test the full timeout once. Keep fresh fixes coming and drain the
        // surface so neither the location deadline nor a full queue ends it.
        long start = SystemClock.elapsedRealtime();
        long nextUpdate = start;
        while (SystemClock.elapsedRealtime() - start < (night ? 10800 : 450)) {
            long now = SystemClock.elapsedRealtime();
            if (now >= nextUpdate) {
                main(() -> {
                    focusUpdate.invoke(projection, moving, panel, night, true);
                    if (now - start < 9400) {
                        check((boolean) focused.invoke(projection), "Moving orbit ended early");
                    }
                });
                nextUpdate = now + 550;
            }
            try (Image ignored = reader.acquireLatestImage()) { /* drain */ }
            SystemClock.sleep(65);
        }
        main(() -> {
            if (night) {
                check(!(boolean) focused.invoke(projection), "Moving orbit exceeded ten seconds");
                check((boolean) available.invoke(projection), "Moving fix unexpectedly expired");
                startOrbit.invoke(projection);
            }
            check((boolean) focused.invoke(projection), "No moving orbit before loss of fix");
            focusUpdate.invoke(projection, moving, panel, night, false);
            check(!(boolean) focused.invoke(projection), "Orbit survived loss of eligibility");
            check(!(boolean) available.invoke(projection), "Manual orbit remained available");
            startOrbit.invoke(projection);
            check(!(boolean) focused.invoke(projection), "Orbit reopened with invalid fix");
        });
        trace.append(night ? "Timed moving orbit and loss of eligibility verified\n"
            : "Manual moving orbit and loss of eligibility verified\n");
    }

    // Render with the signed app's map and JNI bindings. No moving car,
    // route or warning icons can contribute red pixels to the facade check.
    private void harbour(String size, ImageReader reader, boolean night) throws Exception {
        Object camera = type("RoadCamera").getConstructor(type("RoadPoint"), double.class,
            double.class, double.class, boolean.class, boolean.class)
            .newInstance(point(53.54186, 9.98472), 17.7, 29.0, 56.0, false, false);
        List<Object> empty = java.util.Collections.emptyList();
        Object frame = type("RoadFrame").getConstructor(type("RoadCamera"), List.class, List.class,
            String.class, boolean.class, float.class, float.class, double.class,
            boolean.class, boolean.class, int.class, int.class, int.class, boolean.class,
            List.class, boolean.class, boolean.class, boolean.class)
            .newInstance(camera, empty, empty, "arrow", false, 0f, 0f, 0d, false, false,
                0, 0, 0, true, empty, true, false, night);
        long start = SystemClock.elapsedRealtime();
        Bitmap latest = null;
        try {
            while (SystemClock.elapsedRealtime() - start < 5500) {
                main(() -> update.invoke(projection, frame, null, night));
                SystemClock.sleep(160);
                try (Image image = reader.acquireLatestImage()) {
                    if (image == null) continue;
                    if (latest != null) latest.recycle();
                    latest = copy(image);
                }
            }
            check(latest != null, "Harbour view missing");
            publish(size + "-harbour", latest);
            int warm = 0, w = latest.getWidth(), h = latest.getHeight();
            int[] row = new int[w];
            for (int y = h / 5; y < 9 * h / 10; y++) {
                latest.getPixels(row, 0, w, 0, y, w, 1);
                for (int x = w / 4; x < 3 * w / 4; x++) {
                    int r = (row[x] >> 16) & 255, g = (row[x] >> 8) & 255, b = row[x] & 255;
                    // Brick plinth by day, illuminated windows at night.
                    if (night ? r > 165 && r > g + 20 && g > b + 22
                              : r > 105 && r > g + 42 && r > b + 45) warm++;
                }
            }
            trace.append("Harbour facade pixels ").append(warm).append('\n');
            check(warm > (night ? 30 : 1200), "Elbphilharmonie missing from projected map");
        } finally {
            if (latest != null) latest.recycle();
        }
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
                    overviews(size, reader, frame, panel, night);
                    // Simulate a host reserving part of the landscape map.
                    main(() -> {
                        renderer.getMethod("onVisibleAreaChanged", Rect.class)
                            .invoke(projection, new Rect(w / 12, 0, w - w / 30, h));
                        renderer.getMethod("onStableAreaChanged", Rect.class)
                            .invoke(projection, new Rect(0, h / 20, w, h - h / 20));
                    });
                    Object stopped = scene(night, !night, 0.0);
                    Bitmap detail = capture(reader, stopped, panel, night, true);
                    Bitmap rotated = night ? rotateStopped(reader, stopped, panel, detail) : null;
                    publish(size + "-focus", detail);
                    detail.recycle();
                    if (rotated != null) {
                        publish(size + "-rotated", rotated);
                        rotated.recycle();
                    }
                    if (!night) {
                        main(() -> {
                            renderer.getMethod("dismissFocus").invoke(projection);
                            focusUpdate.invoke(projection, stopped, panel, night, true);
                            check(!(boolean) renderer.getMethod("getFocused").invoke(projection),
                                "Auto close-up returned after dismissal");
                        });
                    }
                    movingOrbit(reader, panel, night);
                    main(() -> {
                        renderer.getMethod("onVisibleAreaChanged", Rect.class)
                            .invoke(projection, new Rect(0, 0, w, h));
                        renderer.getMethod("onStableAreaChanged", Rect.class)
                            .invoke(projection, new Rect(0, 0, w, h));
                    });
                    capture(reader, frame, panel, night, false).recycle();
                }
                if (landmarks) harbour(size, reader, night);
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
        if (vehicle != null) focusUpdate = renderer.getMethod("update", type("RoadFrame"),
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
