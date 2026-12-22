package de.nabil.priocar;

import android.app.Activity;
import android.app.Instrumentation;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Rect;
import android.net.Uri;
import android.os.SystemClock;

import androidx.car.app.CarContext;
import androidx.car.app.Session;
import androidx.car.app.model.Action;
import androidx.car.app.model.Row;
import androidx.car.app.model.SearchTemplate;
import androidx.car.app.navigation.model.Maneuver;
import androidx.car.app.navigation.model.MessageInfo;
import androidx.car.app.navigation.model.NavigationTemplate;
import androidx.car.app.navigation.model.RoutingInfo;
import androidx.car.app.navigation.model.Step;
import androidx.car.app.navigation.model.Trip;
import androidx.car.app.testing.SessionController;
import androidx.car.app.testing.TestAppManager;
import androidx.car.app.testing.TestCarContext;
import androidx.car.app.testing.TestScreenManager;
import androidx.car.app.testing.navigation.TestNavigationManager;
import androidx.lifecycle.Lifecycle;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.runner.lifecycle.ActivityLifecycleMonitorRegistry;
import androidx.test.runner.lifecycle.Stage;

import org.junit.Assume;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicReference;

import kotlin.Unit;
import kotlin.jvm.functions.Function1;

import static org.junit.Assert.*;

/** Run on a disposable Android emulator. Location/network test is opt-in. */
@RunWith(AndroidJUnit4.class)
public class CarHostTest {
    private final Instrumentation instrumentation = InstrumentationRegistry.getInstrumentation();
    private TestCarContext car;
    private TestScreenManager screens;
    private TestAppManager app;
    private TestNavigationManager navigation;
    private SessionController controller;
    private CarDrive drive;
    private DriveRuntime runtime;

    // Let Android process Flutter's platform messages between main-thread assertions.
    private void main(Runnable work) throws Throwable {
        AtomicReference<Throwable> failure = new AtomicReference<>();
        instrumentation.runOnMainSync(() -> {
            try { work.run(); }
            catch (Throwable t) { failure.set(t); }
        });
        if (failure.get() != null) throw failure.get();
    }

    private static void noPhone() {
        assertTrue("Unexpected foreground phone activity", ActivityLifecycleMonitorRegistry
            .getInstance().getActivitiesInStage(Stage.RESUMED).isEmpty());
    }

    private NavigationTemplate template(String... required) {
        NavigationTemplate template = (NavigationTemplate) drive.onGetTemplate();
        assertNotNull(template.getActionStrip());
        List<String> labels = new ArrayList<>();
        for (Action action : template.getActionStrip().getActions()) {
            if (action.getTitle() != null) labels.add(action.getTitle().toString());
            assertNotNull(action.getOnClickDelegate());
        }
        assertTrue("Unexpected navigation actions " + labels,
            labels.containsAll(Arrays.asList(required)));
        assertTrue(!labels.isEmpty() && labels.size() <= 4);
        return template;
    }

    private void connect() {
        noPhone();
        car = TestCarContext.createCarContext(instrumentation.getTargetContext().getApplicationContext());
        assertNotNull(car.getFakeHost());
        screens = car.getCarService(TestScreenManager.class);
        app = car.getCarService(TestAppManager.class);
        navigation = car.getCarService(TestNavigationManager.class);
        Session session = new PrioCarService().onCreateSession();
        controller = new SessionController(session, car, new Intent(Intent.ACTION_MAIN));
        controller.moveToState(Lifecycle.State.RESUMED);
        // In 1.8 SessionController advances the public Session registry. The test
        // ScreenManager also needs the context registry used by a real host.
        car.getLifecycleOwner().getRegistry().setCurrentState(Lifecycle.State.RESUMED);
        drive = (CarDrive) screens.getTop();
        runtime = DriveRuntime.Companion.get(car);
        assertTrue(runtime.getConnected());
        assertTrue(runtime.getEngine().getDartExecutor().isExecutingDart());
        assertSame(drive, navigation.getNavigationManagerCallback());
        assertNotNull(app.getSurfaceCallback());
        NavigationTemplate startup = template("Erneut prüfen", "Schließen");
        assertTrue(startup.getNavigationInfo() instanceof MessageInfo);
        assertNull(startup.getMapActionStrip());
    }

    private void awaitFirstFrame() throws Throwable {
        long end = SystemClock.elapsedRealtime() + 20000;
        AtomicReference<Boolean> arrived = new AtomicReference<>(false);
        while (SystemClock.elapsedRealtime() < end) {
            main(() -> {
                NavigationTemplate current = template();
                if (current.getNavigationInfo() instanceof MessageInfo) {
                    String status = ((MessageInfo) current.getNavigationInfo()).getTitle().toString();
                    if (status.startsWith("PrioCar startet") || status.equals("Keine aktuellen Fahrdaten")) {
                        return;
                    }
                    assertFalse(status.isEmpty());
                } else {
                    // The emulator may already have supplied a location fix.
                    assertNotNull(current.getMapActionStrip());
                }
                noPhone();
                arrived.set(true);
            });
            if (arrived.get()) return;
            SystemClock.sleep(80);
        }
        fail("No initial Flutter location or permission state reached the car");
    }

    private static class SearchHost implements CarSearchHost {
        final List<String> queries = new ArrayList<>();
        final List<Function1<? super Object, Unit>> replies = new ArrayList<>();
        CarDestination chosen;

        @Override public void findPlaces(String query, boolean online, Function1<? super Object, Unit> result) {
            queries.add((online ? "online:" : "local:") + query);
            replies.add(result);
        }

        @Override public boolean route(CarDestination goal) {
            chosen = goal;
            return true;
        }
    }

    private void checkSearch() {
        SearchHost host = new SearchHost();
        CarSearch screen = new CarSearch(car, host, null);
        screens.push(screen);
        screen.begin();
        Map<String, Object> saved = new HashMap<>();
        saved.put("name", "Markt 12");
        saved.put("title", "Mein Büro");
        saved.put("source", "Arbeit");
        saved.put("lat", 53.55);
        saved.put("lon", 9.99);
        Map<String, Object> bad = new HashMap<>(saved);
        bad.put("lat", Double.NaN);
        host.replies.get(0).invoke(Arrays.asList(bad, saved));
        SearchTemplate initial = (SearchTemplate) screen.onGetTemplate();
        assertFalse(initial.isShowKeyboardByDefault());
        assertEquals(1, initial.getItemList().getItems().size());
        Row old = (Row) initial.getItemList().getItems().get(0);
        assertEquals("Mein Büro", old.getTitle().toString());
        assertTrue(old.getTexts().toString().contains("Arbeit"));
        assertTrue(old.getTexts().size() <= 2);

        screen.onSearchTextChanged("M");
        screen.onSearchTextChanged("Mein");
        assertEquals(Arrays.asList("local:", "local:M", "local:Mein"), host.queries);
        host.replies.get(2).invoke(Arrays.asList(saved));
        host.replies.get(1).invoke(new ArrayList<>());
        old.getOnClickDelegate().sendClick(new androidx.car.app.OnDoneCallback() {});
        assertNull(host.chosen);
        SearchTemplate filtered = (SearchTemplate) screen.onGetTemplate();
        Row valid = (Row) filtered.getItemList().getItems().get(0);
        valid.getOnClickDelegate().sendClick(new androidx.car.app.OnDoneCallback() {});
        assertEquals("Markt 12", host.chosen.getName());
        assertEquals(53.55, host.chosen.getLat(), .00001);
        assertEquals(9.99, host.chosen.getLon(), .00001);
        assertEquals(3, host.queries.size());
        assertSame(drive, screens.getTop());

        CarSearch external = new CarSearch(car, host, new CarDestination("Bahnhof", null, null));
        screens.push(external);
        external.begin();
        assertEquals("online:Bahnhof", host.queries.get(3));
        host.replies.get(3).invoke("Anfrage fehlgeschlagen");
        assertFalse(((SearchTemplate) external.onGetTemplate()).isLoading());
        external.onSearchSubmitted("Hafen");
        assertEquals("online:Hafen", host.queries.get(4));
        external.onSearchSubmitted("92,10");
        host.replies.get(4).invoke(Arrays.asList(saved));
        assertEquals(5, host.queries.size());
        assertTrue(((SearchTemplate) external.onGetTemplate()).getItemList().getItems().isEmpty());
        external.onSearchTextChanged("");
        screens.popToRoot();
        host.replies.get(5).invoke(Arrays.asList(saved));
        assertSame(drive, screens.getTop());
    }

    private void checkTemplates() {
        // Keep this group synchronous so an actual GPS tick cannot split the sequence.
        Map<String, Object> input = new HashMap<>();
        input.put("located", false);
        input.put("status", "GPS-Signal fehlt");
        drive.sample(input);
        NavigationTemplate waiting = template("Erneut prüfen", "Schließen");
        assertTrue(waiting.getNavigationInfo() instanceof MessageInfo);
        assertNull(waiting.getMapActionStrip());

        Map<String, Object> road = new HashMap<>();
        road.put("camera", Arrays.asList(53.54753, 9.98738, 16.8, 104.0, 40.0, true, false));
        road.put("pins", Arrays.asList(Arrays.asList("car", 53.54753, 9.98738, "car", 5, 104.0)));
        input.put("located", true);
        input.put("status", "Freie Fahrt");
        input.put("road", road);
        drive.sample(input);
        NavigationTemplate ready = template("Ziel suchen", "Schließen");
        List<Action> controls = ready.getMapActionStrip().getActions();
        assertEquals(4, controls.size());
        assertEquals(Action.TYPE_PAN, controls.get(0).getType());
        for (Action icon : controls.subList(1, controls.size())) {
            assertNotNull(icon.getIcon());
            assertNotNull(icon.getOnClickDelegate());
        }

        // A coordinate intent yields an immediate confirmation without geocoding or routing.
        controller.getSession().onNewIntent(new Intent(CarContext.ACTION_NAVIGATE,
            Uri.parse("geo:0,0?q=53.55,9.99%28Testziel%29")));
        assertNotSame(drive, screens.getTop());
        SearchTemplate search = (SearchTemplate) screens.getTop().onGetTemplate();
        assertEquals("Testziel", search.getInitialSearchText());
        assertEquals(1, search.getItemList().getItems().size());
        assertEquals(Action.TYPE_BACK, search.getHeaderAction().getType());
        screens.popToRoot();
        assertSame(drive, screens.getTop());
        checkSearch();

        input.put("working", true);
        input.put("routingFromCar", false);
        drive.sample(input);
        assertEquals(1, template("Schließen").getActionStrip().getActions().size());
        input.put("routingFromCar", true);
        drive.sample(input);
        template("Abbrechen");
        input.put("working", false);
        Map<String, Object> nav = new HashMap<>();
        nav.put("name", "Testziel");
        nav.put("cue", "Rechts abbiegen");
        nav.put("type", "turn");
        nav.put("modifier", "right");
        nav.put("turn", 152);
        nav.put("turnSeconds", 18);
        nav.put("remaining", 1350);
        nav.put("remainingSeconds", 160);
        input.put("nav", nav);
        input.put("activeRoute", true);
        input.put("routeId", 42);
        input.put("fresh", true);
        input.put("status", "Navigation aktiv");
        drive.sample(input);
        NavigationTemplate guiding = template("Route beenden", "Ziel suchen");
        RoutingInfo turn = (RoutingInfo) guiding.getNavigationInfo();
        assertEquals(150.0, turn.getCurrentDistance().getDisplayDistance(), 0.01);
        assertEquals(Maneuver.TYPE_TURN_NORMAL_RIGHT, turn.getCurrentStep().getManeuver().getType());
        assertEquals("Rechts abbiegen", turn.getCurrentStep().getCue().toString());
        assertEquals(160L, guiding.getDestinationTravelEstimate().getRemainingTimeSeconds());
        assertEquals(1, navigation.getNavigationStartedCount());
        Trip trip = navigation.getTripsSent().get(0);
        assertEquals(1, trip.getSteps().size());
        assertEquals(1, trip.getDestinations().size());
        assertEquals(18L, trip.getStepTravelEstimates().get(0).getRemainingTimeSeconds());

        // Cancelling a replacement must not terminate the committed journey.
        input.put("working", true);
        input.put("routingFromCar", true);
        drive.sample(input);
        Action cancel = template("Abbrechen").getActionStrip().getActions().get(0);
        cancel.getOnClickDelegate().sendClick(new androidx.car.app.OnDoneCallback() {});
        template("Route beenden");
        assertEquals(0, navigation.getNavigationEndedCount());
        input.put("working", false);
        input.put("routingFromCar", false);
        drive.sample(input);
        assertTrue(template("Route beenden").getNavigationInfo() instanceof RoutingInfo);
        assertEquals(1, navigation.getNavigationStartedCount());

        // First the fix ages while parked, then location drops altogether.
        // Even a delayed nav payload cannot keep the last maneuver on screen.
        input.put("fresh", false);
        input.put("status", "Standort wird aktualisiert");
        drive.sample(input);
        NavigationTemplate paused = template("Route beenden", "Erneut prüfen");
        assertTrue(paused.getNavigationInfo() instanceof MessageInfo);
        assertNull(paused.getDestinationTravelEstimate());
        assertNull(paused.getMapActionStrip());
        assertTrue(navigation.getTripsSent().get(navigation.getTripsSent().size() - 1).isLoading());
        input.remove("nav");
        input.put("located", false);
        input.put("status", "GPS-Signal fehlt");
        drive.sample(input);
        assertTrue(template("Route beenden").getNavigationInfo() instanceof MessageInfo);
        assertEquals(0, navigation.getNavigationEndedCount());

        input.put("fresh", true);
        input.put("located", true);
        input.put("nav", nav);
        input.put("status", "Navigation aktiv");
        drive.sample(input);
        assertTrue(template("Route beenden").getNavigationInfo() instanceof RoutingInfo);
        assertEquals(1, navigation.getNavigationStartedCount());

        nav.put("offRoute", true);
        drive.sample(input);
        NavigationTemplate lost = template("Neu berechnen", "Route beenden", "Ziel suchen");
        assertTrue(lost.getNavigationInfo() instanceof MessageInfo);
        MessageInfo warning = (MessageInfo) lost.getNavigationInfo();
        assertEquals("Route verlassen", warning.getTitle().toString());
        assertNull(warning.getText());
        List<Trip> trips = navigation.getTripsSent();
        assertTrue(trips.get(trips.size() - 1).isLoading());
        assertEquals(1, navigation.getNavigationStartedCount());
        navigation.getNavigationManagerCallback().onStopNavigation();
        assertEquals(1, navigation.getNavigationEndedCount());
        assertNull(template("Ziel suchen", "Schließen").getNavigationInfo());
        // One already-published location update can follow host focus loss.
        nav.put("offRoute", false);
        drive.sample(input);
        assertNull(template("Ziel suchen", "Schließen").getNavigationInfo());
        assertEquals(1, navigation.getNavigationStartedCount());
        assertFalse(app.getTemplatesReturned().isEmpty());
        noPhone();
    }

    @Test public void shortDisplayCuesKeepTheTurnRoadAndOriginalVoiceInstruction() {
        Map<String, Object> input = new HashMap<>();
        input.put("turn", 152);
        input.put("turnSeconds", 18);
        input.put("remaining", 1350);
        input.put("remainingSeconds", 160);
        input.put("type", "turn");
        input.put("modifier", "slight right");
        input.put("street", "Alter Weg");
        input.put("cue", "Leicht rechts abbiegen · Neuer Wall");
        CarTurn turn = CarTurn.Companion.read(input);
        Step step = turn.trip().getSteps().get(0);
        assertEquals("Leicht rechts · Neuer Wall", step.getCue().toString());
        assertEquals("Leicht rechts", step.getCue().getVariants().get(0).toString());
        assertEquals("Neuer Wall", step.getRoad().toString());
        assertEquals(Maneuver.TYPE_TURN_SLIGHT_RIGHT, step.getManeuver().getType());
        assertEquals(input.get("cue"), turn.getCue());

        input.put("type", "roundabout");
        input.put("cue", "Im Kreisverkehr die 3. Ausfahrt nehmen · Am Markt");
        turn = CarTurn.Companion.read(input);
        step = turn.trip().getSteps().get(0);
        assertEquals("Kreisverkehr, 3. Ausfahrt · Am Markt", step.getCue().toString());
        assertEquals("3. Ausfahrt", step.getCue().getVariants().get(1).toString());
        assertEquals("Am Markt", step.getRoad().toString());
        assertEquals(input.get("cue"), turn.getCue());
    }

    @Test public void narrowProjectionKeepsTheCarClearOfWarningsAndCredits() throws Throwable {
        main(() -> {
            Configuration config = new Configuration();
            config.densityDpi = 160;
            MapOverlay overlay = new MapOverlay(instrumentation.getTargetContext()
                .createConfigurationContext(config));
            overlay.layout(0, 0, 800, 480);
            Rect safe = new Rect(250, 81, 460, 257);
            overlay.insets(safe);
            Map<String, Object> live = new HashMap<>();
            live.put("signal", "red");
            live.put("seconds", 118);
            live.put("bound", "max");
            live.put("kmh", 32);
            live.put("uncertain", true);
            live.put("arrival", "stop");
            live.put("metres", 1600);
            live.put("direction", 315);
            live.put("street", "An der sehr langen Beispielstraße");
            overlay.status(true, PanelFrame.Companion.read(live), false);
            Rect viewport = overlay.viewport();
            assertTrue(safe.contains(viewport));
            assertTrue(viewport.height() >= 72);
            Bitmap frame = Bitmap.createBitmap(800, 480, Bitmap.Config.ARGB_8888);
            try {
                overlay.draw(new Canvas(frame));
                int red = 0, amber = 0, credit = 0;
                for (int y = 0; y < frame.getHeight(); y++) {
                    int[] row = new int[frame.getWidth()];
                    frame.getPixels(row, 0, row.length, 0, y, row.length, 1);
                    for (int x = 0; x < row.length; x++) {
                        int color = row[x];
                        if (color == 0) continue;
                        if (!safe.contains(x, y)) fail("Overlay escaped host bounds");
                        if (color == 0xffff7772) red++;
                        if (color == 0xffffc365) amber++;
                        if (y >= viewport.bottom) credit++;
                        if (Math.abs(viewport.centerX() - x) <= 21 &&
                            Math.abs(viewport.centerY() - y) <= 21) fail("Car marker obscured");
                    }
                }
                assertTrue(red > 10 && amber > 100 && credit > 200);
                live.put("seconds", 117);
                overlay.status(true, PanelFrame.Companion.read(live), true);
                assertEquals(viewport, overlay.viewport());
                overlay.status(true, null, true);
                assertEquals(safe.top, overlay.viewport().top);
                frame.eraseColor(0);
                overlay.draw(new Canvas(frame));
                assertEquals(0, frame.getPixel(safe.centerX(), safe.top + 16));
            } finally {
                frame.recycle();
            }
        });
    }

    @Test public void unsignedForkAndRampDoNotInventALeftTurn() {
        Map<String, Object> input = new HashMap<>();
        input.put("cue", "Ausfahrt nehmen");
        input.put("modifier", "straight");
        for (String type : Arrays.asList("fork", "on ramp", "off ramp")) {
            input.put("type", type);
            assertEquals(Maneuver.TYPE_STRAIGHT, CarTurn.Companion.read(input).getKind());
        }
        input.put("modifier", "");
        assertEquals(Maneuver.TYPE_UNKNOWN, CarTurn.Companion.read(input).getKind());
    }

    private void disconnect() {
        if (controller == null) return;
        controller.moveToState(Lifecycle.State.DESTROYED);
        car.getLifecycleOwner().getRegistry().setCurrentState(Lifecycle.State.DESTROYED);
        controller = null;
        assertFalse(runtime.getConnected());
        assertNull(app.getSurfaceCallback());
        assertNull(navigation.getNavigationManagerCallback());
    }

    @Test public void carFirstLaunchTurnAndReconnect() throws Throwable {
        try {
            main(this::connect);
            awaitFirstFrame();
            main(this::checkTemplates);
        } finally {
            main(this::disconnect);
        }
        // The idle engine teardown is posted to the main queue by DriveRuntime.
        try {
            main(this::connect);
            awaitFirstFrame();
        } finally {
            main(this::disconnect);
        }
    }

    private void awaitDisplay(boolean route) throws Throwable {
        AtomicReference<Boolean> ready = new AtomicReference<>(false);
        long end = SystemClock.elapsedRealtime() + 24000;
        while (SystemClock.elapsedRealtime() < end) {
            main(() -> {
                NavigationTemplate current = template();
                if (current.getMapActionStrip() == null) return;
                if (route && !(current.getNavigationInfo() instanceof RoutingInfo)) return;
                if (route) {
                    assertNotNull(current.getDestinationTravelEstimate());
                    assertTrue(current.getDestinationTravelEstimate().getRemainingTimeSeconds() > 0);
                }
                ready.set(true);
            });
            if (ready.get()) return;
            SystemClock.sleep(160);
        }
        fail(route ? "No OSRM turn reached the host" : "No fresh emulator GPS reached the host");
    }

    /** Explicitly opt in only on the synthetic Hamburg AVD with continuously injected fixes. */
    @Test public void simulatedHamburgRouteSurvivesPhoneAttachment() throws Throwable {
        Assume.assumeTrue("true".equals(InstrumentationRegistry.getArguments().getString("hamburg")));
        Assume.assumeTrue("ranchu".equals(android.os.Build.HARDWARE) ||
            "goldfish".equals(android.os.Build.HARDWARE));
        try {
            main(this::connect);
            awaitDisplay(false);
            main(() -> {
                noPhone();
                drive.route(new CarDestination("Hamburg Hauptbahnhof", 53.552333, 10.00611));
            });
            awaitDisplay(true);
            main(() -> {
                noPhone();
                assertEquals(1, navigation.getNavigationStartedCount());
                assertFalse(navigation.getTripsSent().isEmpty());
                assertFalse(ProjectionLocation.Companion.getDenied());
            });
            Activity phone = instrumentation.startActivitySync(
                new Intent(instrumentation.getTargetContext(), MainActivity.class)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            try {
                SystemClock.sleep(1800);
                awaitDisplay(true);
                main(() -> assertSame(runtime, DriveRuntime.Companion.get(phone)));
            } finally {
                main(phone::finish);
            }
            SystemClock.sleep(2500);
            awaitDisplay(true);
            main(() -> {
                noPhone();
                navigation.getNavigationManagerCallback().onStopNavigation();
                assertNull(template().getNavigationInfo());
            });
        } finally {
            main(this::disconnect);
        }
    }
}
