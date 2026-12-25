# These are the same entry points used by the on-device rendering checks.
-keep class de.nabil.priocar.PanelHub { *; }
-keep class de.nabil.priocar.TripService { *; }
-keep class de.nabil.priocar.TripService$Companion { *; }
-keep class de.nabil.priocar.PanelArt { *; }
-keep class de.nabil.priocar.PanelFrame { *; }
-keep class de.nabil.priocar.PanelFrame$Companion { *; }
# The storage smoke test constructs an isolated instance with synthetic data.
-keep class de.nabil.priocar.ProtectedKey {
    public <init>(java.lang.String, java.lang.String);
    public java.lang.String read(android.content.Context);
    public void save(android.content.Context, java.lang.String);
    public void clear(android.content.Context);
}
# Do not inline the optional android.car API into code loaded on ordinary phones.
-keep class de.nabil.priocar.AutomotivePort { *; }
-keep class de.nabil.priocar.AutomotivePort$* { *; }
# The projection smoke test drives the same surface callback as the car host.
-keep class de.nabil.priocar.ProjectionMap { *; }
-keep class de.nabil.priocar.RoadFrame { *; }
-keep class de.nabil.priocar.RoadPin { *; }
-keep class de.nabil.priocar.RoadCamera { *; }
-keep class de.nabil.priocar.RoadPoint { *; }
-keep class androidx.car.app.SurfaceContainer { *; }
