package local.priocar.autotest;

import android.app.Activity;
import android.app.Instrumentation;
import android.app.Notification;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.Bundle;
import android.os.SystemClock;
import android.service.notification.StatusBarNotification;
import android.util.Log;

import java.lang.reflect.Method;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.FutureTask;

import static android.app.Notification.*;
import static android.media.MediaMetadata.*;

/** Signed release smoke test. Never bind a MediaBrowser: TripService must start CarMedia. */
public final class TripCheck extends Instrumentation {
    private static final String PKG = "de.nabil.priocar";
    private static final int BASIC_ID = 9510, MEDIA_ID = 9512;
    private static final String RED = "Grün in 18 s  ·  max. 32 km/h";
    private static final String GREEN = "Rot in 14 s  ·  min. 23 km/h";
    private static final String CAMERA = "240 m · Amsinckstraße · Richtung NO";
    private static final String SHORT_RED = "Grün in 18 s · max. 32 km/h";
    private static final String SHORT_GREEN = "Rot in 14 s · min. 23 km/h";
    private static final String SHORT_CAMERA = "Blitzer · 240 m";
    private boolean shade;
    private boolean windows;
    private Context app;
    private volatile Activity activity;

    // The system can recreate the phone activity during a configuration change.
    @Override public void callActivityOnResume(Activity current) {
        super.callActivityOnResume(current);
        if ((PKG + ".MainActivity").equals(current.getClass().getName())) activity = current;
    }
    private NotificationManager manager;
    private Object trip;
    private Method publish, disable;
    private String last;
    private MediaController media;

    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        shade = args != null && "true".equals(args.getString("shade"));
        windows = args != null && "true".equals(args.getString("windows"));
        start();
    }

    private <T> T main(Callable<T> code) throws Exception {
        FutureTask<T> call = new FutureTask<>(code);
        runOnMainSync(call);
        return call.get();
    }

    private static void check(boolean ok, String why) {
        if (!ok) throw new AssertionError(why);
    }

    private void report(String text) {
        Bundle result = new Bundle();
        result.putString("stream", "\n" + text + "\n");
        sendStatus(1, result);
    }

    private void startTrip() throws Exception {
        app = getTargetContext().getApplicationContext();
        check(PKG.equals(app.getPackageName()), "Wrong target");
        manager = app.getSystemService(NotificationManager.class);
        check(manager.areNotificationsEnabled(), "Notifications disabled");
        ClassLoader loader = app.getClassLoader();
        Class<?> service = loader.loadClass(PKG + ".TripService");
        trip = service.getField("Companion").get(null);
        Method enable = trip.getClass().getMethod("enable", Activity.class);
        disable = trip.getClass().getMethod("disable", Context.class);
        publish = trip.getClass().getMethod("publish", Context.class, Map.class);
        Class<?> hub = loader.loadClass(PKG + ".PanelHub");
        Object instance = hub.getField("INSTANCE").get(null);
        Method getMedia = hub.getMethod("getMedia");

        if (activity == null || activity.isDestroyed() || activity.isFinishing()) {
            activity = startActivitySync(new Intent(Intent.ACTION_MAIN)
                .setClassName(PKG, PKG + ".MainActivity").addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK));
        }
        check(main(() -> Boolean.TRUE.equals(enable.invoke(trip, activity))), "TripService.enable failed");
        long deadline = SystemClock.uptimeMillis() + 8000;
        do {
            StatusBarNotification row = notice();
            if (row != null && row.getId() == BASIC_ID && main(() -> getMedia.invoke(instance) != null)) return;
            SystemClock.sleep(80);
        } while (SystemClock.uptimeMillis() < deadline);
        throw new AssertionError("TripService did not start CarMedia and notification 9510: " + last);
    }

    private void feed(Map<String, Object> frame) throws Exception {
        main(() -> publish.invoke(trip, app, frame));
    }

    private static PendingIntent action(Notification n, String title) {
        if (n.actions != null) {
            for (Notification.Action a : n.actions) {
                if (title.contentEquals(a.title)) return a.actionIntent;
            }
        }
        throw new AssertionError("Missing action " + title);
    }

    private StatusBarNotification notice() {
        // startForeground switches IDs asynchronously. Never choose between two settled cards.
        long deadline = SystemClock.uptimeMillis() + 2000;
        do {
            StatusBarNotification basic = null, mediaCard = null;
            for (StatusBarNotification row : manager.getActiveNotifications()) {
                Notification n = row.getNotification();
                if (row.getId() == BASIC_ID) {
                    check(basic == null, "Duplicate notification " + BASIC_ID);
                    basic = row;
                } else if (row.getId() == MEDIA_ID) {
                    check(mediaCard == null, "Duplicate notification " + MEDIA_ID);
                    mediaCard = row;
                } else {
                    check(!"priocar.location".equals(n.getChannelId()) && !n.extras.containsKey(EXTRA_MEDIA_SESSION),
                        "Separate trip notification " + row.getId());
                }
            }
            if (basic == null || mediaCard == null) {
                StatusBarNotification result = basic != null ? basic : mediaCard;
                last = "no notification";
                if (result != null) {
                    Notification n = result.getNotification();
                    last = result.getId() + " | " + n.extras.getString(EXTRA_TEMPLATE) +
                        " | " + text(n, EXTRA_TITLE) + " | " + text(n, EXTRA_TEXT);
                }
                return result;
            }
            SystemClock.sleep(60);
        } while (SystemClock.uptimeMillis() < deadline);
        throw new AssertionError("9510 and 9512 still posted together after 2 seconds");
    }

    private static String text(Notification n, String key) {
        return n.extras.getCharSequence(key, "").toString();
    }

    private static void checkClear(Notification n) {
        check(n.extras.getParcelable(EXTRA_PICTURE,android.graphics.Bitmap.class) == null &&
            n.extras.getParcelable(EXTRA_PICTURE_ICON,android.graphics.drawable.Icon.class) == null &&
            n.getLargeIcon() == null && text(n,EXTRA_PICTURE_CONTENT_DESCRIPTION).isEmpty(),
            "Artwork leaked beyond the current private notification");
        for (String key : new String[]{EXTRA_TITLE, EXTRA_TEXT, EXTRA_SUB_TEXT, EXTRA_TITLE_BIG, EXTRA_BIG_TEXT}) {
            String s = text(n, key);
            check(!s.contains("Grün in") && !s.contains("Rot in") && !s.contains("km/h") &&
                !s.contains("Amsinckstraße") && !s.contains("240 m"), "Unexpected trip data in " + key);
        }
    }

    private Notification expect(boolean playing, String title, String detail) {
        long end = SystemClock.uptimeMillis() + 3500;
        int id = playing ? MEDIA_ID : BASIC_ID;
        do {
            StatusBarNotification row = notice();
            if (row != null && row.getId() == id) {
                Notification n = row.getNotification();
                boolean style = Notification.MediaStyle.class.getName().equals(n.extras.getString(EXTRA_TEMPLATE));
                MediaSession.Token token = n.extras.getParcelable(EXTRA_MEDIA_SESSION, MediaSession.Token.class);
                if (style == playing && (token != null) == playing &&
                    title.equals(text(n, EXTRA_TITLE)) && detail.equals(text(n, EXTRA_TEXT))) {
                    check((n.flags & FLAG_FOREGROUND_SERVICE) != 0, id + " lost foreground service status");
                    check(n.visibility == VISIBILITY_PRIVATE && n.publicVersion != null, "No private notice");
                    checkClear(n.publicVersion);
                    if (!playing && !title.equals("Fahrtanzeige aktiv")) {
                        check(Notification.BigPictureStyle.class.getName().equals(n.extras.getString(EXTRA_TEMPLATE)),
                            "No expanded live artwork");
                        check(n.getLargeIcon() == null && !n.extras.getBoolean(EXTRA_SHOW_BIG_PICTURE_WHEN_COLLAPSED),
                            "Picture should not consume the collapsed text area");
                        android.graphics.Bitmap image = n.extras.getParcelable(
                            EXTRA_PICTURE,android.graphics.Bitmap.class);
                        check(image != null && image.getWidth() > 0 && image.getHeight() > 0,
                            "Missing live bitmap");
                        check(!text(n, EXTRA_TEXT).contains("Amsinckstraße"), "Collapsed camera text too long");
                        if (detail.equals(SHORT_CAMERA)) {
                            check(text(n,EXTRA_PICTURE_CONTENT_DESCRIPTION).contains("Amsinckstraße"),
                                "Camera detail missing from expanded artwork");
                        }
                    }
                    check(action(n, "Beenden") != null && action(n, playing ? "Pause" : "Medienkarte") != null,
                        "Missing action: " + last);
                    if (playing) {
                        media = new MediaController(app, token);
                        check(PKG.equals(media.getPackageName()), "Wrong session owner");
                    }
                    report((playing ? "MediaStyle " : "Basic ") + id + " | " + title + " | " + detail);
                    return n;
                }
            }
            SystemClock.sleep(60);
        } while (SystemClock.uptimeMillis() < end);
        throw new AssertionError("Expected ID " + id + ", title=" + title + ", detail=" + detail +
            ", got " + last);
    }

    private void playback(boolean playing, String title, String detail) {
        long end = SystemClock.uptimeMillis() + 1400;
        do {
            PlaybackState state = media.getPlaybackState();
            MediaMetadata meta = media.getMetadata();
            String artist = meta == null ? null : meta.getString(METADATA_KEY_ARTIST);
            if (state != null && meta != null &&
                state.getState() == (playing ? PlaybackState.STATE_PLAYING : PlaybackState.STATE_PAUSED) &&
                title.equals(meta.getString(METADATA_KEY_TITLE)) &&
                detail.equals(artist == null ? "" : artist) &&
                (playing || meta.getString(METADATA_KEY_ART_URI) == null)) return;
            SystemClock.sleep(50);
        } while (SystemClock.uptimeMillis() < end);
        throw new AssertionError("Unexpected media state or metadata for " + title);
    }

    private void capture(String stage, Map<String, Object> live) throws Exception {
        // Allow SystemUI to settle. Keep the synthetic fix fresh during host-side screencap.
        SystemClock.sleep(350);
        StatusBarNotification row = notice();
        int id = "media".equals(stage) ? MEDIA_ID : BASIC_ID;
        check(row != null && row.getId() == id, "Expected settled " + id + ", got " + last);
        if (!shade) return;
        // The system player is created asynchronously after the first token.
        // Settle the layout before pulling the shade down on software-rendered devices.
        if ("media".equals(stage)) {
            for (int i = 0; i < 6; i++) {
                feed(live);
                SystemClock.sleep(500);
            }
        }
        report("@SHADE " + stage);
        // Keep the frame live while ADB captures both pixels and the visible UI.
        for (int i = 0; i < 15; i++) {
            if (live != null) feed(live);
            SystemClock.sleep(500);
        }
    }

    private void checks() throws Exception {
        startTrip();
        // Wait for the map to complete the cold-start work before simulating a trip.
        if (shade) SystemClock.sleep(3500);
        Map<String, Object> red = new HashMap<>();
        red.put("signal", "red");
        red.put("seconds", 18);
        red.put("bound", "max");
        red.put("kmh", 32);
        red.put("metres", 240);
        red.put("street", "Amsinckstraße");
        red.put("direction", 45.0);

        // Test a direct stop from the player, then exercise the complete flow
        // after leaving PrioCar. Only the initial trip start needs the activity.
        feed(red);
        action(expect(false, SHORT_RED, SHORT_CAMERA), "Medienkarte").send();
        Notification playing = expect(true, RED, CAMERA);
        playback(true, RED, CAMERA);
        endTrip(playing);
        startTrip();
        check(main(() -> activity.moveTaskToBack(true)), "Could not background PrioCar");
        SystemClock.sleep(800);
        feed(red);
        Notification basic = expect(false, SHORT_RED, SHORT_CAMERA);
        capture("basic", red);
        Map<String, Object> estimate = new HashMap<>(red);
        estimate.put("seconds", 160);
        estimate.put("kmh", 100);
        estimate.put("uncertain", true);
        feed(estimate);
        expect(false, "Grün in ≈160s · max. ≈100km/h", SHORT_CAMERA);
        capture("estimate", estimate);
        feed(red);
        expect(false, SHORT_RED, SHORT_CAMERA);
        action(basic, "Medienkarte").send();
        expect(true, RED, CAMERA);
        playback(true, RED, CAMERA);
        capture("media", red);

        Map<String, Object> green = new HashMap<>();
        green.put("signal", "green");
        green.put("seconds", 14);
        green.put("bound", "min");
        green.put("kmh", 23);
        feed(green);
        expect(true, GREEN, "");
        playback(true, GREEN, "");
        SystemClock.sleep(350);
        media.getTransportControls().pause();
        Notification paused = expect(false, SHORT_GREEN, "");
        playback(false, "–", "");
        capture("paused", green);

        feed(red);
        expect(false, SHORT_RED, SHORT_CAMERA);
        SystemClock.sleep(350);
        action(paused, "Medienkarte").send();
        expect(true, RED, CAMERA);
        playback(true, RED, CAMERA);
        feed(red);
        long start = SystemClock.uptimeMillis();
        SystemClock.sleep(1600);
        expect(true, RED, CAMERA);
        Notification expired = expect(false, "Fahrtanzeige aktiv", "Warte auf aktuelle Fahrdaten");
        long elapsed = SystemClock.uptimeMillis() - start;
        check(elapsed >= 2050 && elapsed < 4500, "Unexpected expiry after " + elapsed + " ms");
        checkClear(expired);
        playback(false, "–", "");
        report("Data cleared after " + elapsed + " ms");
        capture("expired", null);
        endTrip(expired);
    }

    private void endTrip(Notification current) throws Exception {
        action(current, "Beenden").send();
        long deadline = SystemClock.uptimeMillis() + 4000;
        while (notice() != null && SystemClock.uptimeMillis() < deadline) SystemClock.sleep(60);
        SystemClock.sleep(250);
        check(notice() == null, "Beenden left a notification: " + last);
        report("Beenden cleared 9510 and 9512");
    }

    private void liveFrame(Map<String,Object> frame, long ms) throws Exception {
        long end = SystemClock.uptimeMillis() + ms;
        do {
            feed(frame);
            SystemClock.sleep(350);
        } while (SystemClock.uptimeMillis() < end);
    }

    private Notification status() {
        for (StatusBarNotification n : manager.getActiveNotifications()) {
            if (n.getId() == 9513) return n.getNotification();
        }
        return null;
    }

    private void expectIndicator(String expected) {
        long end = SystemClock.uptimeMillis() + 1600;
        do {
            Notification current = status();
            if (expected == null || !manager.canPostPromotedNotifications()) {
                if (current == null) return;
            } else if (current != null && expected.equals(current.getShortCriticalText())) {
                String symbol = expected.endsWith("m") ? "camera_symbol" : "panel_symbol";
                check(current.getSmallIcon() != null &&
                        symbol.equals(app.getResources().getResourceEntryName(current.getSmallIcon().getResId())),
                        "Unexpected status symbol");
                check(current.hasPromotableCharacteristics(), "Notification cannot be promoted");
                check(current.getTimeoutAfter() > 0 && current.getTimeoutAfter() <= 3000,
                    "Unbounded stale indicator after process death");
                check(current.visibility == VISIBILITY_PRIVATE, "Status notification exposed on lock screen");
                check(current.extras.getBoolean("android.requestPromotedOngoing"), "No promotion requested");
                check(!text(current.publicVersion,EXTRA_TITLE).contains(expected), "Private chip in public version");
                report("Promotable " + expected + " promoted=" + ((current.flags & FLAG_PROMOTED_ONGOING) != 0));
                return;
            }
            SystemClock.sleep(70);
        } while (SystemClock.uptimeMillis()<end);
        throw new AssertionError("Unexpected promoted-notification state for " + expected);
    }

    // Optional Android 16 AVD sequence. The host presses HOME and takes
    // captures at each @DRIVE signal. Leave the system GPS provider off so
    // that these synthetic frames are the only producer during the test.
    private void windows() throws Exception {
        startTrip();
        Map<String,Object> frame = new HashMap<>();
        frame.put("fix", true);
        frame.put("signal", "red");
        frame.put("seconds", 18);
        frame.put("bound", "max");
        frame.put("kmh", 32);
        frame.put("metres", 240);
        frame.put("street", "Amsinckstraße");
        frame.put("direction", 45.0);
        frame.put("picture", true);
        frame.put("indicator", "status");
        frame.put("value", "camera");
        liveFrame(frame, 3800);
        expectIndicator(null);
        report("Live updates allowed=" + manager.canPostPromotedNotifications());
        report("@DRIVE leave");
        long deadline = SystemClock.uptimeMillis() + 14000;
        do {
            liveFrame(frame, 700);
        } while (!main(() -> activity.isInPictureInPictureMode()) &&
            SystemClock.uptimeMillis() < deadline);
        check(main(() -> activity.isInPictureInPictureMode()), "Expected system picture-in-picture after Home");
        liveFrame(frame, 2400);
        expectIndicator("240m");
        report("@DRIVE home");
        liveFrame(frame, 5000);
        Map<String,Object> nav = new HashMap<>();
        nav.put("turn", 180.0);
        nav.put("cue", "Rechts abbiegen · Neuer Wall");
        nav.put("type","turn");
        nav.put("modifier","right");
        nav.put("laneMeters",180.0);
        nav.put("lanes", java.util.Arrays.asList(
            java.util.Arrays.asList(-1,"left"), java.util.Arrays.asList(-1,"straight"),
            java.util.Arrays.asList(1,"straight","right"), java.util.Arrays.asList(0,"right")));
        frame.put("turnInfo",nav);
        frame.put("value","signal");
        frame.put("metres",130);
        frame.put("signal","green");
        frame.put("bound","min");
        frame.put("seconds",14);
        liveFrame(frame, 1800);
        expectIndicator("🟢14s");
        report("@DRIVE turn");
        liveFrame(frame, 5000);
        frame.put("indicator","capsule");
        liveFrame(frame, 1000);
        expectIndicator(null);
        report("@DRIVE capsule");
        liveFrame(frame, 5000);
        frame.put("indicator","off");
        liveFrame(frame, 1300);
        check(main(() -> activity.isInPictureInPictureMode()), "Indicator disabled picture-in-picture");
        expectIndicator(null);
        SystemClock.sleep(3100);
        report("@DRIVE expired");
        SystemClock.sleep(2300);
        report("@DRIVE resume");
        liveFrame(frame, 4900);
        check(!main(() -> activity.isInPictureInPictureMode()), "Activity did not resume");
        frame.put("indicator","status");
        frame.put("picture",false);
        frame.put("value","camera");
        liveFrame(frame,1400);
        expectIndicator(null);
        report("@DRIVE leave");
        liveFrame(frame,5000);
        check(!main(() -> activity.isInPictureInPictureMode()), "Picture appeared despite explicit opt-out");
        expectIndicator("130m");
        report("@DRIVE status");
        liveFrame(frame,6500);
        expectIndicator("130m");
        main(() -> disable.invoke(trip, app));
        SystemClock.sleep(1500);
        expectIndicator(null);
        check(notice() == null, "Trip notification survived stop");
        report("Independent picture and live status cycle complete");
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        boolean ok = false;
        try {
            if (windows) windows(); else checks();
            ok = true;
            result.putString("stream", "\nPRIOCAR_TRIP_PASSED\n");
        } catch (Throwable t) {
            result.putString("stream", "\n" + Log.getStackTraceString(t));
        } finally {
            if (!ok && disable != null) {
                try { main(() -> disable.invoke(trip, app)); }
                catch (Exception e) { Log.e("TripCheck", "Cleanup failed", e); }
            }
            if (activity != null) runOnMainSync(activity::finish);
        }
        finish(ok ? -1 : 0, result);
    }
}
