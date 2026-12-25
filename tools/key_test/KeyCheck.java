package local.priocar.keytest;

import android.app.Instrumentation;
import android.content.Context;
import android.os.Build;
import android.os.Bundle;

import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.util.Arrays;

/** Storage-only test. Only synthetic data in the dedicated test namespace. */
public final class KeyCheck extends Instrumentation {
    private static final String PKG = "de.nabil.priocar";
    private static final String ALIAS = PKG + ".test.credential";
    private static final String FILE = "test-credential";
    private String stage = "target check";

    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        start();
    }

    private static boolean aliasPresent() throws Exception {
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        return store.containsAlias(ALIAS);
    }

    private static String synthetic(char fill) {
        char[] tail = new char[33];
        Arrays.fill(tail, fill);
        return "AIza" + new String(tail) + "_-";
    }

    private static void check(boolean ok) {
        if (!ok) throw new AssertionError();
    }

    private static void reject(Object key, Method save, Context app, String invalid) throws Exception {
        try {
            save.invoke(key, app, invalid);
            throw new AssertionError();
        } catch (InvocationTargetException e) {
            if (!(e.getCause() instanceof IllegalArgumentException)) throw e;
        }
    }

    private void runChecks() throws Exception {
        Context app = getTargetContext().getApplicationContext();
        check(PKG.equals(app.getPackageName()));
        check("ranchu".equals(Build.HARDWARE) || "goldfish".equals(Build.HARDWARE));
        Class<?> type = app.getClassLoader().loadClass(PKG + ".ProtectedKey");
        Object key = type.getConstructor(String.class, String.class).newInstance(ALIAS, FILE);
        Method read = type.getMethod("read", Context.class);
        Method save = type.getMethod("save", Context.class, String.class);
        Method clear = type.getMethod("clear", Context.class);
        Path dir = app.getNoBackupFilesDir().toPath();
        Path file = dir.resolve(FILE);
        Path pending = dir.resolve(FILE + ".new");

        // Never enter cleanup when anything was present before this test.
        stage = "storage must be empty";
        check(Files.notExists(file) && Files.notExists(pending) && !aliasPresent());
        check(read.invoke(key, app) == null);
        try {
            String first = synthetic('a');
            String second = synthetic('7');
            stage = "syntax before storage";
            reject(key, save, app, "");
            reject(key, save, app, first.substring(1));
            reject(key, save, app, first + "x");
            reject(key, save, app, first.replace('A', 'B'));
            reject(key, save, app, first.replace('_', '/'));
            check(Files.notExists(file) && !aliasPresent());

            stage = "encrypted round trip";
            save.invoke(key, app, first);
            check(first.equals(read.invoke(key, app)) && aliasPresent());
            byte[] original = Files.readAllBytes(file);
            check(!new String(original, StandardCharsets.ISO_8859_1).contains(first));
            check(Files.notExists(pending));

            stage = "failed validation preserves saved value";
            reject(key, save, app, first + "\n");
            check(Arrays.equals(original, Files.readAllBytes(file)));
            check(first.equals(read.invoke(key, app)));

            stage = "fresh encryption and replacement";
            save.invoke(key, app, first);
            check(!Arrays.equals(original, Files.readAllBytes(file)));
            save.invoke(key, app, second);
            check(second.equals(read.invoke(key, app)) && Files.notExists(pending));

            stage = "clear and recreate";
            clear.invoke(key, app);
            clear.invoke(key, app);
            check(read.invoke(key, app) == null && !aliasPresent());
            save.invoke(key, app, second);
            check(second.equals(read.invoke(key, app)));
        } finally {
            String previous = stage;
            stage = "cleanup";
            clear.invoke(key, app);
            check(Files.notExists(file) && Files.notExists(pending) && !aliasPresent());
            check(read.invoke(key, app) == null);
            stage = previous;
        }
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        try {
            runChecks();
            result.putString("stream", "\nPRIOCAR_KEY_PASSED\n");
            finish(-1, result);
        } catch (Throwable failure) {
            Throwable cause = failure.getCause() == null ? failure : failure.getCause();
            // Never include arguments, exception messages or stored data in output.
            result.putString("stream", "\nKey test failed at " + stage + " (" +
                cause.getClass().getSimpleName() + ")\n");
            finish(0, result);
        }
    }
}
