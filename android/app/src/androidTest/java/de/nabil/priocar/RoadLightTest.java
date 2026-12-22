package de.nabil.priocar;

import android.content.Context;
import android.graphics.PointF;
import android.graphics.drawable.BitmapDrawable;
import android.view.View;
import android.widget.ImageView;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import org.junit.Test;
import org.junit.runner.RunWith;

import static org.junit.Assert.*;

@RunWith(AndroidJUnit4.class)
public class RoadLightTest {
    @Test public void expiredSignalReplacesGreenBeforeTheNextCameraMovement() {
        var instrumentation = InstrumentationRegistry.getInstrumentation();
        instrumentation.runOnMainSync(() -> {
            Context context = instrumentation.getTargetContext();
            RoadIcons icons = new RoadIcons(context);
            RoadLight light = new RoadLight(context, icons);
            ImageView image = light.getView();
            RoadPoint line = new RoadPoint(53.54753, 9.98738);
            light.update(new RoadPin("light", line, "green", 3, 0));
            light.place(new PointF(100, 200));
            assertEquals(View.VISIBLE, image.getVisibility());
            assertSame(icons.get("green"), ((BitmapDrawable) image.getDrawable()).getBitmap());
            assertEquals(100f, image.getX() + image.getDrawable().getIntrinsicWidth() / 2f, .01f);

            light.update(new RoadPin("light", line, "unknown", 3, 0));
            assertSame(icons.get("unknown"), ((BitmapDrawable) image.getDrawable()).getBitmap());
            light.place(new PointF(Float.NaN, 0));
            assertEquals(View.INVISIBLE, image.getVisibility());
            light.place(new PointF(50, 90));
            assertEquals(View.VISIBLE, image.getVisibility());
            assertEquals(90f, image.getY() + image.getDrawable().getIntrinsicHeight() / 2f, .01f);

            light.update(null);
            light.place(new PointF(50, 90));
            assertEquals(View.INVISIBLE, image.getVisibility());
            assertNull(image.getDrawable());
        });
    }
}
