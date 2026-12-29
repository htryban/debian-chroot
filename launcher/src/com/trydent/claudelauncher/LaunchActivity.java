package com.trydent.claudelauncher;

import android.app.Activity;
import android.os.Bundle;
import android.widget.Toast;
import java.io.InputStream;
import java.io.OutputStream;

/** Hands assets/launch.py to Python in the Debian chroot as root, then closes. */
public class LaunchActivity extends Activity {
    // Leaves this app's cgroup first, or Android would freeze the helper along with the app.
    // Mounts the chroot because nothing else has done so yet right after a reboot.
    private static final String CMD =
            "echo $$ > /sys/fs/cgroup/cgroup.procs; exec nsenter -t 1 -m -- sh -c '"
            + "M=/data/adb/modules/debian-chroot; . $M/config.sh; . $M/lib.sh; mount_all $DEB_ROOT;"
            + " exec chroot $DEB_ROOT /usr/bin/env -i HOME=/root LANG=C.UTF-8"
            + " PATH=/root/.local/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin python3 - %s'";
    private static final String ACTION_NEW = "com.trydent.claudelauncher.NEW_SESSION";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        String cmd = String.format(CMD, ACTION_NEW.equals(getIntent().getAction()) ? "new" : "open");
        new Thread(() -> {
            boolean ok;
            try {
                Process p = new ProcessBuilder("su", "-c", cmd).redirectErrorStream(true).start();
                try (InputStream in = getAssets().open("launch.py");
                        OutputStream out = p.getOutputStream()) {
                    in.transferTo(out);
                }
                p.getInputStream().readAllBytes();
                ok = p.waitFor() == 0;
            } catch (Exception e) {
                ok = false;
            }
            final boolean success = ok;
            runOnUiThread(() -> {
                if (!success) {
                    Toast.makeText(this, "Couldn't start Claude: root or the Debian chroot isn't available",
                            Toast.LENGTH_LONG).show();
                }
                finish();
            });
        }).start();
    }
}
