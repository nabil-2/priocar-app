package de.nabil.priocar;

import android.graphics.Bitmap;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import java.util.HashMap;
import java.util.Map;
import org.junit.Test;
import org.junit.runner.RunWith;

import static org.junit.Assert.*;

@RunWith(AndroidJUnit4.class)
public class PanelMotionTest {
    private static Map<String,Object> sample() {
        Map<String,Object> data = new HashMap<>();
        data.put("signal", "red");
        data.put("seconds", 18);
        data.put("bound", "max");
        data.put("kmh", 32);
        data.put("uncertain", true);
        data.put("metres", 240);
        data.put("street", "Amsinckstraße");
        return data;
    }

    @Test public void extendedSpeedRangeIsAcceptedOnlyWithTheCorrectBound() {
        Map<String,Object> data = sample();
        for (int kmh : new int[] {71, 83, 100}) {
            data.put("kmh", kmh);
            assertEquals(Integer.valueOf(kmh), PanelFrame.Companion.read(data).getSpeed());
        }
        data.put("kmh", 101);
        assertNull(PanelFrame.Companion.read(data).getSpeed());
        data.put("kmh", 100);
        data.put("signal", "green");
        assertNull(PanelFrame.Companion.read(data).getSpeed());
        data.put("bound", "min");
        assertEquals(Integer.valueOf(100), PanelFrame.Companion.read(data).getSpeed());
    }

    @Test public void tintOnlyChangesTheSignalAreaOfMediaAndWidgetArtwork() {
        for (int[] size : new int[][] {{480,480}, {640,240}}) {
            int w = size[0], h = size[1];
            Map<String,Object> data = sample();
            Bitmap plain = PanelArt.draw(PanelFrame.Companion.read(data), w, h);
            for (String value : new String[] {"fits", "borderline", "stop"}) {
                data.put("arrival", value);
                PanelFrame frame = PanelFrame.Companion.read(data);
                assertNotNull(frame.getArrival());
                assertEquals("Grün in ca. 18 s  ·  max. ca. 32 km/h", frame.getTitle());
                assertEquals("240 m · Amsinckstraße", frame.getDetail());
                Bitmap tinted = PanelArt.draw(frame, w, h);
                assertNotEquals(plain.getPixel(w/8,h/12), tinted.getPixel(w/8,h/12));
                for (int y=0; y<h; y+=3) {
                    for (int x=0; x<w; x+=3) {
                        if (x>w/2 || y>h*.61) assertEquals(plain.getPixel(x,y),tinted.getPixel(x,y));
                    }
                }
            }
        }
    }

    @Test public void queueWinsOverArrivalAndSpeedWithoutHidingTheCamera() {
        Map<String,Object> data = sample();
        data.put("arrival", "fits");
        data.put("queueMetres", 80);
        PanelFrame frame = PanelFrame.Companion.read(data);
        assertNull(frame.getArrival());
        assertNull(frame.getSeconds());
        assertNull(frame.getSpeed());
        assertEquals("Rot · 80 m · Stockender Verkehr", frame.getTitle());
        assertEquals("240 m · Amsinckstraße", frame.getDetail());
        data.remove("queueMetres");
        data.remove("metres");
        assertEquals("Passt voraussichtlich", PanelFrame.Companion.read(data).getDetail());
        data.put("signal","amber");
        assertNull(PanelFrame.Companion.read(data).getArrival());
    }
}
