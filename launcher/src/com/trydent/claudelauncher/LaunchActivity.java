package com.trydent.claudelauncher;

import android.app.Activity;
import android.os.Bundle;
import android.widget.Toast;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

/** Hands assets/launch.py to Python in the Debian chroot as root, then closes. */
public class LaunchActivity extends Activity {
    // Leaves this app's cgroup first, or Android would freeze the helper along with the app.
    // Mounts the chroot because nothing else has done so yet right after a reboot.
    private static final String CMD =
            "echo $$ > /sys/fs/cgroup/cgroup.procs; exec nsenter -t 1 -m -- sh -c '"
            + "M=/data/adb/modules/debian-chroot; . $M/config.sh; . $M/lib.sh; mount_all $DEB_ROOT;"
            + " exec chroot $DEB_ROOT /usr/bin/env -i HOME=/root LANG=C.UTF-8"
            + " PATH=/root/.local/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin python3 - %s'";

    /** What to do, from the tapped icon or shortcut (res/xml/shortcuts.xml). */
    private static String mode(String action) {
        if ("com.trydent.claudelauncher.NEW_SESSION".equals(action)) return "new";
        if ("com.trydent.claudelauncher.RESUME_LATEST".equals(action)) return "resume";
        if ("com.trydent.claudelauncher.EXIT_ALL".equals(action)) return "exit";
        return "open";
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        String mode = mode(getIntent().getAction());
        String cmd = String.format(CMD, mode);
        new Thread(() -> {
            boolean ok;
            String result = "";
            try {
                Process p = new ProcessBuilder("su", "-c", cmd).redirectErrorStream(true).start();
                try (InputStream in = getAssets().open("launch.py");
                        OutputStream out = p.getOutputStream()) {
                    in.transferTo(out);
                }
                String output = new String(p.getInputStream().readAllBytes(), StandardCharsets.UTF_8).trim();
                result = output.substring(output.lastIndexOf('\n') + 1);
                ok = p.waitFor() == 0;
            } catch (Exception e) {
                ok = false;
            }
            final boolean success = ok;
            final String message = result;
            runOnUiThread(() -> {
                if (!success) {
                    Toast.makeText(this, "Couldn't reach Claude: root or the Debian chroot isn't available",
                            Toast.LENGTH_LONG).show();
                } else if (mode.equals("exit")) {
                    Toast.makeText(this, message, Toast.LENGTH_SHORT).show();
                }
                finish();
            });
        }).start();
    }
}
