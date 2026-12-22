# These are the same entry points used by the on-device rendering checks.
-keep class de.nabil.priocar.PanelHub { *; }
-keep class de.nabil.priocar.TripService { *; }
-keep class de.nabil.priocar.TripService$Companion { *; }
-keep class de.nabil.priocar.PanelArt { *; }
-keep class de.nabil.priocar.PanelFrame { *; }
-keep class de.nabil.priocar.PanelFrame$Companion { *; }
-keep class de.nabil.priocar.NavigationKey { *; }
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
