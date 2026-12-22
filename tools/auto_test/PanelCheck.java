package local.priocar.autotest;

import android.app.Instrumentation;
import android.content.ComponentName;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.media.MediaMetadata;
import android.media.browse.MediaBrowser;
import android.media.browse.MediaBrowser.MediaItem;
import android.media.session.MediaController;
import android.media.session.PlaybackState;
import android.net.Uri;
import android.os.Bundle;
import android.os.SystemClock;
import android.util.Base64;
import android.util.Log;

import java.io.ByteArrayOutputStream;
import java.io.FileNotFoundException;
import java.io.InputStream;
import java.lang.reflect.Method;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

import static android.media.MediaMetadata.*;

/** Separate instrumentation APK. No location service, network or Flutter activity required. */
public final class PanelCheck extends Instrumentation {
    private static final String PKG = "de.nabil.priocar";
    private static final String GREEN = "Rot in 14 s  ·  min. 23 km/h";
    private static final String LONG = "Beispielstraße am Alten Bahnhof und an der Langen Brücke";
    private final StringBuilder trace = new StringBuilder();
    private final CountDownLatch ready = new CountDownLatch(1);
    private Context app;
    private MediaBrowser browser;
    private MediaController media;
    private String item, failure;
    private Method sample, read, draw;
    private Object companion;

    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        start();
    }

    private static void check(boolean ok, String why) {
        if (!ok) throw new AssertionError(why);
    }

    private void failBrowser(String why) {
        failure = why;
        ready.countDown();
    }

    private final MediaBrowser.SubscriptionCallback content = new MediaBrowser.SubscriptionCallback() {
        @Override public void onError(String parent) { failBrowser("subscription " + parent); }
        @Override public void onChildrenLoaded(String parent, List<MediaItem> rows) {
            if (rows.size() != 1) { failBrowser("unexpected child count " + rows.size()); return; }
            MediaItem row = rows.get(0);
            trace.append(parent).append(" → ").append(row.getDescription().getTitle()).append('\n');
            if (parent.equals(browser.getRoot()) && row.isBrowsable()) {
                browser.subscribe(row.getMediaId(), this);
            } else if (!parent.equals(browser.getRoot()) && row.isPlayable()) {
                item = row.getMediaId();
                ready.countDown();
            } else failBrowser("expected a tab followed by a playable item");
        }
    };

    private void connect() throws Exception {
        runOnMainSync(() -> {
            browser = new MediaBrowser(app, new ComponentName(PKG, PKG + ".CarMedia"),
                new MediaBrowser.ConnectionCallback() {
                    @Override public void onConnected() {
                        media = new MediaController(app, browser.getSessionToken());
                        browser.subscribe(browser.getRoot(), content);
                    }
                    @Override public void onConnectionFailed() { failBrowser("connection rejected"); }
                    @Override public void onConnectionSuspended() { failBrowser("connection suspended"); }
                }, null);
            browser.connect();
        });
        check(ready.await(8, TimeUnit.SECONDS) && failure == null && item != null,
            "MediaBrowser failed or timed out: " + failure);
    }

    private MediaMetadata expect(int state, String title, String detail) {
        long end = SystemClock.elapsedRealtime() + 1800;
        String actual = "no metadata";
        do {
            MediaMetadata meta = media.getMetadata();
            PlaybackState play = media.getPlaybackState();
            if (meta != null && play != null) {
                String name = meta.getString(METADATA_KEY_TITLE);
                String line = meta.getString(METADATA_KEY_ARTIST);
                actual = play.getState() + " | " + name + " | " + line;
                if (state == play.getState() && title.equals(name) && detail.equals(line == null ? "" : line)) {
                    trace.append(actual).append('\n');
                    return meta;
                }
            }
            SystemClock.sleep(40);
        } while (SystemClock.elapsedRealtime() < end);
        throw new AssertionError("Expected " + state + " | " + title + " | " + detail + ", got " + actual);
    }

    private static Map<String,Object> signal(boolean red) {
        Map<String,Object> data = new HashMap<>();
        data.put("signal", red ? "red" : "green");
        data.put("seconds", red ? 18 : 14);
        data.put("bound", red ? "max" : "min");
        data.put("kmh", red ? 32 : 23);
        return data;
    }

    private void inject(Map<String,Object> data) throws Exception {
        AtomicReference<Throwable> error = new AtomicReference<>();
        runOnMainSync(() -> {
            try { sample.invoke(null, app, data); }
            catch (Throwable t) { error.set(t); }
        });
        if (error.get() != null) throw new Exception(error.get());
    }

    // Keep each Binder status message small, including its UTF-16 encoding.
    private void png(String name, Bitmap bitmap) {
        ByteArrayOutputStream buffer = new ByteArrayOutputStream();
        check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, buffer), "PNG " + name);
        byte[] bytes = buffer.toByteArray();
        for (int i = 0; i < bytes.length; i += 12000) {
            int length = Math.min(12000, bytes.length - i);
            Bundle result = new Bundle();
            result.putString("stream", "\n@PNG " + name + " " + i + " " +
                Base64.encodeToString(bytes, i, length, Base64.NO_WRAP) + "\n");
            sendStatus(1, result);
        }
    }

    private Uri capture(String name, Map<String,Object> data, String title, String detail) throws Exception {
        MediaMetadata meta = expect(PlaybackState.STATE_PLAYING, title, detail);
        check(item.equals(meta.getString(METADATA_KEY_MEDIA_ID)), "wrong media item");
        check(title.equals(meta.getString(METADATA_KEY_DISPLAY_TITLE))
            && detail.equals(meta.getString(METADATA_KEY_DISPLAY_SUBTITLE)), "wrong display text");
        String url = meta.getString(METADATA_KEY_ALBUM_ART_URI);
        check(url != null && url.equals(meta.getString(METADATA_KEY_DISPLAY_ICON_URI))
            && url.equals(meta.getString(METADATA_KEY_ART_URI)), "inconsistent artwork URIs");
        Uri uri = Uri.parse(url);
        check("content".equals(uri.getScheme()) && (PKG + ".art").equals(uri.getAuthority()),
            "unexpected provider " + uri);
        Bitmap cover;
        try (InputStream stream = app.getContentResolver().openInputStream(uri)) {
            cover = BitmapFactory.decodeStream(stream);
        }
        check(cover != null && cover.getWidth() == cover.getHeight() && cover.getWidth() >= 320,
            "invalid cover");
        Object frame = read.invoke(companion, data);
        Bitmap expected = (Bitmap) draw.invoke(null, frame, cover.getWidth(), cover.getHeight());
        // Compare opaque pixels, avoiding PNG alpha rounding at the rounded corners.
        int samples = 0, differences = 0, goldTimer = 0, goldSpeed = 0;
        for (int y = 0; y < cover.getHeight(); y += 3) {
            for (int x = 0; x < cover.getWidth(); x += 3) {
                int pixel = expected.getPixel(x, y);
                if ((pixel >>> 24) != 255) continue;
                samples++;
                int actual = cover.getPixel(x, y);
                if (pixel != actual) differences++;
                // In the camera-free uncertainty case only the two numbers are gold.
                if (actual == 0xffffc363 && y >= cover.getHeight() / 2) {
                    if (x < cover.getWidth() / 2) goldTimer++;
                    else goldSpeed++;
                }
            }
        }
        check(samples > 1000 && differences == 0, "wrong or stale cover " + name);
        if ("uncertain".equals(name)) {
            check(goldTimer > 30 && goldSpeed > 30, "expected gold countdown and speed");
        }
        png(name + "-cover", cover);
        png(name + "-wide", (Bitmap) draw.invoke(null, frame, 640, 240));
        return uri;
    }

    private void revoked(Uri old) throws Exception {
        try (InputStream stream = app.getContentResolver().openInputStream(old)) {
            throw new AssertionError("Old artwork URI still open");
        } catch (FileNotFoundException expected) {
            trace.append("Old URI revoked\n");
        }
    }

    private void cleared() {
        MediaMetadata empty = expect(PlaybackState.STATE_PAUSED, "–", "");
        for (String key : new String[]{METADATA_KEY_ART_URI, METADATA_KEY_ALBUM_ART_URI,
                METADATA_KEY_DISPLAY_ICON_URI, METADATA_KEY_DISPLAY_TITLE, METADATA_KEY_DISPLAY_SUBTITLE}) {
            check(empty.getString(key) == null, "uncleared field " + key);
        }
    }

    private void checks() throws Exception {
        app = getTargetContext().getApplicationContext();
        check(PKG.equals(app.getPackageName()), "wrong test target");
        connect();
        cleared();
        ClassLoader loader = app.getClassLoader();
        sample = loader.loadClass(PKG + ".PanelHub").getMethod("sample", Context.class, Map.class);
        Class<?> frame = loader.loadClass(PKG + ".PanelFrame");
        companion = frame.getField("Companion").get(null);
        read = companion.getClass().getMethod("read", Map.class);
        draw = loader.loadClass(PKG + ".PanelArt").getMethod("draw", frame, int.class, int.class);
        MediaController.TransportControls controls = media.getTransportControls();

        Map<String,Object> red = signal(true);
        red.put("metres", 240);
        red.put("street", "Amsinckstraße");
        red.put("direction", 45.0);
        inject(red);
        controls.playFromMediaId(item, null);
        Uri first = capture("red", red, "Grün in 18 s  ·  max. 32 km/h", "240 m · Amsinckstraße · Richtung NO");

        Map<String,Object> uncertain = signal(true);
        uncertain.put("seconds", 20);
        uncertain.put("kmh", 11);
        uncertain.put("uncertain", true);
        inject(uncertain);
        Uri estimate = capture("uncertain", uncertain, "Grün in ca. 20 s  ·  max. ca. 11 km/h", "");
        revoked(first);

        Map<String,Object> green = signal(false);
        inject(green);
        Uri second = capture("green", green, GREEN, "");
        revoked(estimate);
        controls.pause();
        cleared();
        revoked(second);

        Map<String,Object> longer = signal(false);
        longer.put("metres", 1250);
        longer.put("street", LONG);
        longer.put("direction", 225.0);
        inject(longer);
        controls.play();
        Uri third = capture("long", longer, GREEN, "1250 m · " + LONG + " · Richtung SW");
        SystemClock.sleep(3250);
        cleared();
        revoked(third);
        trace.append("Expired without another sample\n");
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        boolean ok = false;
        try {
            checks();
            ok = true;
        } catch (Throwable t) {
            trace.append(Log.getStackTraceString(t));
        } finally {
            if (browser != null) runOnMainSync(browser::disconnect);
        }
        if (ok) trace.append("PRIOCAR_PANEL_PASSED\n");
        result.putString("stream", "\n" + trace);
        finish(ok ? -1 : 0, result);
    }
}
