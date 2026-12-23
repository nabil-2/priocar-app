package de.nabil.priocar;

import android.content.Context;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.RectF;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.io.File;
import java.io.FileOutputStream;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

import static org.junit.Assert.*;

@RunWith(AndroidJUnit4.class)
public class RoadIconsTest {
    private static final String[] KEYS = {
        "goal", "dot", "car", "camera", "active", "mobile", "activeMobile",
        "red", "prepare", "green", "amber", "unknown", "home", "work", "via1", "via8"
    };

    private static final List<String> CAMERAS = Arrays.asList(
        "camera", "mobile", "active", "activeMobile"
    );

    private RoadIcons icons(int dpi) {
        Context app = InstrumentationRegistry.getInstrumentation().getTargetContext();
        Configuration config = new Configuration(app.getResources().getConfiguration());
        config.densityDpi = dpi;
        return new RoadIcons(app.createConfigurationContext(config));
    }

    @Test public void placePinsUseTipEvenIfIdIsReused() {
        for (String icon : KEYS) {
            RoadPin pin = new RoadPin("same-id", new RoadPoint(53.55, 10), icon, 1, 0);
            boolean pointed = icon.equals("goal") || icon.equals("home") ||
                icon.equals("work") || icon.startsWith("via") || CAMERAS.contains(icon);
            assertEquals(icon, pointed ? 1f : .5f, pin.getAnchor().getY(), 0);
            assertEquals(icon, pointed ? "bottom" : "center", pin.getAnchor().getAlignment());
        }
    }

    @Test public void savedPlacesAndNumberedStopsHaveDistinctReadableGlyphs() {
        for (int dpi : new int[]{160, 240, 420}) {
            RoadIcons icons = icons(dpi);
            assertFalse(icons.get("home").sameAs(icons.get("work")));
            for (int i = 1; i <= 8; i++) {
                Bitmap stop = icons.get("via" + i);
                for (int j = 1; j < i; j++) assertFalse(stop.sameAs(icons.get("via" + j)));
                int size = stop.getHeight(), white = 0;
                for (int y = size / 6; y < size * 3 / 5; y++) {
                    for (int x = size / 3; x < size * 2 / 3; x++) {
                        if (Color.red(stop.getPixel(x, y)) > 200) white++;
                    }
                }
                assertTrue("Missing digit " + i + " at " + dpi, white > size * size / 70);
                assertTrue(Color.alpha(stop.getPixel(size / 2, size - 1)) > 40);
            }
        }
    }

    @Test public void needleEndsAtBottomCenterAtDifferentDisplayDensities() {
        for (int dpi : new int[]{160, 240, 420, 480}) {
            RoadIcons icons = icons(dpi);
            Bitmap pin = icons.get("goal");
            int width = pin.getWidth(), height = pin.getHeight();
            assertEquals(dpi, pin.getDensity());
            assertEquals(Math.round(48 * dpi / 160f), height);
            assertSame(pin, icons.get("goal"));
            int cx = width / 2, cy = Math.round(height * 18.5f / 48);
            assertEquals(0xffa50e0e, pin.getPixel(cx, cy));
            for (int direction : new int[]{-1, 1}) {
                int radius = Math.round(width * 10f / 48);
                assertEquals(0xffea4335, pin.getPixel(cx + direction * radius, cy));
                assertEquals(0xffea4335, pin.getPixel(cx, cy + direction * radius));
            }
            // Last scanline intersects the tip, not a circular badge or a flat base.
            int y = height - 1;
            assertTrue(Color.alpha(pin.getPixel(width / 2, y)) > 40);
            for (int x = 0; x < width; x++) {
                if (Math.abs(x + .5 - width / 2.0) > width * .10) {
                    assertTrue(Color.alpha(pin.getPixel(x, y)) < 32);
                }
            }
            int shaft = pin.getPixel(width / 2, height * 4 / 5);
            assertTrue(Color.red(shaft) > 160 && Color.green(shaft) < 100);
        }
    }

    private static boolean red(int pixel) {
        return Color.alpha(pixel) > 110 && Color.red(pixel) > 175 &&
            Color.green(pixel) < 130 && Color.blue(pixel) < 140;
    }

    @Test public void cameraPinsHaveASolidEquilateralFaceAndBottomTip() {
        for (int dpi : new int[]{160, 240, 420, 480}) {
            RoadIcons icons = icons(dpi);
            for (String id : CAMERAS) {
                String label = id + " at " + dpi;
                Bitmap marker = icons.get(id);
                int size = marker.getWidth();
                boolean mobile = id.equals("mobile") || id.equals("activeMobile");
                int dp = id.startsWith("active") ? 42 : 34;
                assertEquals(label, dpi, marker.getDensity());
                assertEquals(label, Math.round(dp * dpi / 160f), size);
                assertEquals(label, size, marker.getHeight());
                int fill = mobile ? 0xfff1372b : 0xffe52234;
                // Below the sparkle, each horizontal slice is solid red.
                // Its width equals twice the distance to the red tip / sqrt(3).
                for (float row : new float[]{.41f, .55f, .72f}) {
                    int y = Math.round(size * row);
                    int left = size, right = -1;
                    for (int x = 0; x < size; x++) {
                        if (red(marker.getPixel(x, y))) {
                            left = Math.min(left, x);
                            right = x;
                        }
                    }
                    double expected = 2 * (size * (44.48 / 48) - y - .5) / Math.sqrt(3);
                    assertEquals(label, expected, right - left + 1, 2.0);
                    assertEquals(label, size - 1, left + right, 1.0);
                    for (int x = left + 2; x <= right - 2; x++) {
                        assertEquals(label, fill, marker.getPixel(x, y));
                    }
                }
                assertTrue(label, Color.alpha(marker.getPixel(size / 2, size - 1)) > 20);
                for (int x = 0; x < size; x++) {
                    if (Math.abs(x + .5 - size / 2.0) > size * .10) {
                        assertTrue(label, Color.alpha(marker.getPixel(x, size - 1)) < 32);
                    }
                }
            }
        }
    }

    @Test public void sparkleIsWhiteWithARedEdgeAboveTheRightCorner() {
        for (int dpi : new int[]{160, 240, 420, 480}) {
            RoadIcons icons = icons(dpi);
            for (String id : CAMERAS) {
                Bitmap marker = icons.get(id);
                int size = marker.getWidth();
                int x = (int) (size * 39.5f / 48f), y = (int) (size * 9.3f / 48f);
                assertEquals(id, Color.WHITE, marker.getPixel(x, y));
                int edge = 0;
                for (int j = 0; j < size * .14; j++) {
                    for (int i = 0; i < size; i++) {
                        int pixel = marker.getPixel(i, j);
                        if (i < size * .62) assertFalse(id, red(pixel));
                        else if (red(pixel)) edge++;
                    }
                }
                assertTrue(id, edge > size * size / 500);
            }
        }
    }

    @Test public void mediaAndWidgetArtworkUseTheSameRedCameraMarker() {
        PanelFrame camera = PanelFrame.Companion.read(Collections.singletonMap("metres", 500));
        for (int[] size : new int[][]{{280, 120}, {480, 480}, {640, 240}, {640, 384}}) {
            Bitmap panel = PanelArt.draw(camera, size[0], size[1]);
            int redPixels = 0, whitePixels = 0;
            for (int y = size[1] * 3 / 5; y < size[1]; y++) {
                for (int x = 0; x < size[0] / 5; x++) {
                    int pixel = panel.getPixel(x, y);
                    if (pixel == 0xffe52234) redPixels++;
                    if (Color.red(pixel) > 220 && Color.green(pixel) > 220 &&
                        Color.blue(pixel) > 220) whitePixels++;
                }
            }
            assertTrue(redPixels > 20);
            assertTrue(whitePixels > 0);
        }
    }

    @Test public void cachedWarningsAndSimultaneousLampsStayDistinct() {
        RoadIcons icons = icons(320);
        for (String key : KEYS) assertSame(key, icons.get(key), icons.get(key));
        assertFalse(icons.get("active").sameAs(icons.get("activeMobile")));
        assertFalse(icons.get("camera").sameAs(icons.get("mobile")));
        String[] phases = {"red", "amber", "green", "prepare", "unknown"};
        int[] lamps = {1, 2, 4, 3, 0};
        for (int i = 0; i < phases.length; ++i) {
            Bitmap signal = icons.get(phases[i]);
            for (int j = 0; j < 3; ++j) {
                int color = signal.getPixel(signal.getWidth() / 2, signal.getHeight() * (j + 1) / 4);
                boolean on = Color.red(color) > 180 || Color.green(color) > 180;
                assertEquals(phases[i] + " lens " + j, (lamps[i] & (1 << j)) != 0, on);
            }
        }
    }

    // Optional design review from the same cached Android bitmaps used on the map.
    @Test public void renderDayAndNightSheetWhenRequested() throws Exception {
        if (!"true".equals(InstrumentationRegistry.getArguments().getString("markerSheet"))) return;
        Context app = InstrumentationRegistry.getInstrumentation().getTargetContext();
        RoadIcons icons = icons(480);
        int cell = 186;
        Bitmap sheet = Bitmap.createBitmap(KEYS.length * cell, 2 * cell, Bitmap.Config.ARGB_8888);
        Canvas canvas = new Canvas(sheet);
        canvas.drawColor(0xffedf1f5);
        canvas.save();
        canvas.clipRect(0, cell, sheet.getWidth(), sheet.getHeight());
        canvas.drawColor(0xff172332);
        canvas.restore();
        for (int i = 0; i < KEYS.length; ++i) {
            Bitmap image = icons.get(KEYS[i]);
            for (int row = 0; row < 2; ++row) {
                float x = i * cell + (cell - image.getWidth()) / 2f;
                float y = row * cell + (cell - image.getHeight()) / 2f;
                canvas.drawBitmap(image, null, new RectF(x, y, x + image.getWidth(), y + image.getHeight()), null);
            }
        }
        try (FileOutputStream stream = new FileOutputStream(new File(app.getCacheDir(), "markers.png"))) {
            assertTrue(sheet.compress(Bitmap.CompressFormat.PNG, 100, stream));
        }
    }
}
